"""Sign in to Feishin through real SSO and play the scanned test song."""

import json
import os
import re
import sqlite3
from urllib.parse import parse_qs, urlsplit

from playwright.sync_api import expect, sync_playwright


PORTAL = "https://home.shved.org/keys"
MUSIC_KEY = PORTAL + "/suboxide/auto-key"
ORIGINS = ("https://music.shved.org", "https://music.shved.org:8443")
expect.set_options(timeout=60_000)


def key_for(username):
    with sqlite3.connect("/media/suboxide/suboxide.db") as database:
        row = database.execute(
            "SELECT api_key FROM users WHERE username = ?", (username,)
        ).fetchone()
    return row[0] if row else None


def login(context, origin, username, status=200):
    page = context.new_page()
    page.set_default_timeout(60_000)
    navigations = []
    page.on("framenavigated", lambda frame: navigations.append(frame.url)
            if frame == page.main_frame else None)
    page.goto(origin)
    expect(page.locator("#username-textfield")).to_be_visible()
    page.locator("#username-textfield").fill(username)
    page.locator("#password-textfield").fill("password")
    with page.expect_response(
        lambda response: response.url == MUSIC_KEY
        and response.request.method == "POST" and response.status == status
    ) as credential:
        page.locator("#sign-in-button").click()
    expect(page).to_have_url(re.compile("^" + re.escape(origin) + r"/(?:#.*)?$"))
    assert all("apiKey=" not in url and "api_key=" not in url for url in navigations)
    return page, credential.value


def play_song(page, origin):
    page.locator('a[href="#/library/songs"]').click()
    song = page.get_by_text("NAS test song", exact=True).first
    expect(song).to_be_visible()
    with page.expect_response(
        lambda response: urlsplit(response.url).path in ("/rest/stream", "/rest/stream.view")
    ) as stream:
        song.dblclick()
    response = stream.value
    assert response.status in (200, 206), response.status
    parsed = urlsplit(response.url)
    assert parsed.scheme + "://" + parsed.netloc == origin, response.url
    page.wait_for_function(r"""origin => [...document.querySelectorAll('audio')].some(audio => {
        const source = new URL(audio.currentSrc || audio.src, window.location.href);
        return source.origin === origin && /^\/rest\/stream(?:\.view)?$/.test(source.pathname)
            && !audio.paused && audio.currentTime > 0 && audio.readyState >= 2;
    })""", arg=origin)


def previous_identity_is_blocked(context, page, origin, previous_key):
    page.close()
    context.clear_cookies()
    page, response = login(context, origin, "resident")
    assert response.json()["apiKey"] == key_for("resident")
    expect(page.locator('a[href="#/library/songs"]')).to_be_visible()
    page.locator("#global-search-container button").first.click()
    page.get_by_text("Music", exact=True).first.click()
    saved_servers = page.get_by_role("menuitem", name="Music", exact=True)
    expect(saved_servers).to_have_count(2)
    requests = []
    page.on("request", lambda request: requests.append((request.url, request.post_data or "")))
    saved_servers.first.click()
    expect(page.get_by_role("link", name="Sign in with SSO", exact=True)).to_be_visible()
    expect(page.locator('a[href="#/library/songs"]')).to_have_count(0)
    page.wait_for_load_state("networkidle")
    assert all(previous_key not in (
        parse_qs(urlsplit(url).query).get("apiKey", [])
        + parse_qs(body).get("apiKey", [])
    ) for url, body in requests)


with sync_playwright() as playwright, playwright.chromium.launch(
    executable_path=os.environ["SSO_CHROMIUM"],
    headless=True,
    args=["--no-sandbox", "--disable-dev-shm-usage"],
) as browser:
    first_key = None
    for origin in ORIGINS:
        with browser.new_context() as context:
            page, response = login(context, origin, "music-only")
            credential = response.json()
            assert credential["username"] == "music-only", credential
            key = credential["apiKey"]
            assert re.fullmatch(r"[0-9a-f]{64}", key)
            assert key_for("music-only") == key
            assert key not in page.url
            assert response.headers["access-control-allow-origin"] == origin
            assert response.headers["access-control-allow-credentials"] == "true"
            assert response.headers["cache-control"] == "no-store"
            if first_key is None:
                first_key = key
            else:
                assert key == first_key
            page.get_by_role("button", name="Dismiss", exact=True).click()
            play_song(page, origin)
            with page.expect_response(
                lambda result: result.url == MUSIC_KEY and result.status == 200
            ) as reloaded:
                page.reload()
            assert reloaded.value.json()["apiKey"] == key
            expect(page.locator('a[href="#/library/songs"]')).to_be_visible()
            state = json.loads(page.evaluate(
                "localStorage.getItem('store_authentication')"
            ))["state"]["currentServer"]
            assert state["username"] == "music-only", state
            assert state["url"] == origin, state
            manager = context.request.get(PORTAL + "/", max_redirects=0)
            assert manager.status == 403, manager.text()
            if origin == ORIGINS[0]:
                previous_identity_is_blocked(context, page, origin, key)

    for username in ("portal-only", "excluded"):
        with browser.new_context() as context:
            page, response = login(context, ORIGINS[0], username, status=403)
            expect(page.get_by_role("alert")).to_have_text(
                "You do not have access to this music service."
            )
            assert key_for(username) is None
            assert "apiKey" not in response.text()

print("Fresh SSO login, browser playback, both ports, key reuse and group denial passed")
