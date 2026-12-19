"""Exercise the NAS portal through nginx, real Authelia and Suboxide."""

import re
from pathlib import Path

import requests


ORIGIN = "https://home.shved.org"
PORTAL = ORIGIN + "/keys/"
AUTH = ORIGIN + "/auth"


def session():
    client = requests.Session()
    client.trust_env = False
    client.verify = "/etc/ssl/certs/ca-certificates.crt"
    return client


def login(username):
    client = session()
    response = client.post(
        AUTH + "/api/firstfactor",
        json={
            "username": username,
            "password": "password",
            "targetURL": PORTAL,
            "keepMeLoggedIn": False,
        },
        headers={"Origin": ORIGIN, "Referer": AUTH + "/"},
        timeout=30,
    )
    assert response.status_code == 200, response.text
    return client


def music(key, method, **extra):
    return requests.get(
        "http://127.0.0.1:4040/rest/" + method,
        params={
            "apiKey": key,
            "f": "json",
            "v": "1.16.1",
            "c": "nas-integration",
            **extra,
        },
        timeout=30,
    )


internal = session().get(ORIGIN + "/internal/authelia/authz", timeout=30)
assert internal.status_code == 404

anonymous = session().get(PORTAL, allow_redirects=False, timeout=30)
assert anonymous.status_code == 302, anonymous.text
assert anonymous.headers["Location"].startswith(AUTH)

denied = login("excluded")
for path in ("", "keys", "auth/login", "assets/htmx-2.0.11.min.js"):
    response = denied.get(PORTAL + path, allow_redirects=False, timeout=30)
    assert response.status_code == 403, (path, response.status_code)

limited = login("portal-only")
response = limited.get(PORTAL, timeout=30)
assert response.status_code == 200, response.text
assert response.url == PORTAL, response.url
response = limited.post(
    PORTAL + "keys", data={"service": "suboxide"}, timeout=30
)
assert response.status_code == 403, response.text

resident = login("resident")
response = resident.get(PORTAL, timeout=30)
assert response.status_code == 200, response.text
assert response.url == PORTAL, response.url
assert any("/keys/auth/callback?" in hop.url for hop in response.history)
assert "resident" in response.text
asset = resident.get(PORTAL + "assets/htmx-2.0.11.min.js", timeout=30)
assert asset.status_code == 200
assert "javascript" in asset.headers["Content-Type"]

response = resident.post(
    PORTAL + "keys", data={"service": "suboxide"}, timeout=30
)
assert response.status_code == 200, response.text
key = re.search(r'value="([0-9a-f]{64})"', response.text).group(1)
assert music(key, "ping").json()["subsonic-response"]["status"] == "ok"
assert music("invalid-key", "ping").json()["subsonic-response"][
    "status"
] == "failed"

songs = music(key, "getRandomSongs", size=1).json()["subsonic-response"]
song = songs["randomSongs"]["song"][0]
assert song["title"] == "NAS test song", song
audio = music(key, "stream", id=song["id"], format="raw")
assert audio.status_code == 200
assert audio.content == Path("/media/Music2/test.flac").read_bytes()

response = resident.post(
    PORTAL + "keys/delete", data={"id": key}, timeout=30
)
assert response.status_code == 200
assert music(key, "ping").json()["subsonic-response"]["status"] == "failed"
response = resident.post(
    PORTAL + "keys", data={"service": "suboxide"}, timeout=30
)
new_key = re.search(r'value="([0-9a-f]{64})"', response.text).group(1)
assert new_key != key
Path("/tmp/nas-portal-key").write_text(new_key)
print("OIDC, group access, key issuance, playback and revocation passed")
