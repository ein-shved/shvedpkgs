{ testers, lib }:
let
  fixtureTranslations = {
    Username = {
      en = ''Quoted "name" and literal $(printf unexpected)'';
      ru = "Базовое имя";
      "ru-RU" = "Имя из фикстуры";
    };
    Password.en = "line one\nline two";
  };
in
testers.runNixOSTest {
  name = "nas-authentication";
  requiredFeatures.kvm = false;
  nodes.machine =
    { pkgs, ... }:
    let
      tls = pkgs.runCommand "nas-test-tls" { } ''
        mkdir -p "$out"
        ${lib.getExe pkgs.openssl} req -x509 -newkey rsa:2048 -nodes \
          -keyout ca.key -out "$out/ca.pem" -days 36500 \
          -subj /CN=NAS-test-CA \
          -addext basicConstraints=critical,CA:TRUE \
          -addext keyUsage=critical,keyCertSign,cRLSign
        ${lib.getExe pkgs.openssl} req -new -newkey rsa:2048 -nodes \
          -keyout "$out/key.pem" -out server.csr -subj /CN=home.shved.org
        cat > extensions.cnf <<'EOF'
        basicConstraints=critical,CA:FALSE
        keyUsage=critical,digitalSignature,keyEncipherment
        extendedKeyUsage=serverAuth
        subjectAltName=DNS:home.shved.org,DNS:music.shved.org
        EOF
        ${lib.getExe pkgs.openssl} x509 -req -in server.csr \
          -CA "$out/ca.pem" -CAkey ca.key -CAcreateserial \
          -out "$out/cert.pem" -days 36500 -extfile extensions.cnf
      '';
      music = pkgs.runCommand "nas-test-music.flac" { } ''
        ${lib.getExe pkgs.ffmpeg} -f lavfi -i sine=frequency=440 \
          -t 5 -metadata title="NAS test song" -metadata artist="NAS" \
          -metadata album="Integration" -f flac "$out"
      '';
    in
    {
      imports = [
        ../../config/services/nas/authelia
        ../../config/services/nas/authelia/oidc.nix
        ../../config/services/nas/authelia/users.nix
        ../../config/services/nas/api-key-generator
        ../../config/services/nas/nginx
        ../../config/services/suboxide
      ];
      virtualisation.memorySize = 2048;
      hardware.isNas = true;
      user = {
        name = "resident";
        humanName = "NAS Resident";
        mail = "resident@example.test";
      };
      networking.extraHosts = "127.0.0.1 home.shved.org music.shved.org";
      services.mediaStore = "/media";
      services.suboxide.environmentFile = lib.mkForce null;
      users.groups.navidrome = { };
      users.users.navidrome = {
        isSystemUser = true;
        group = "navidrome";
      };
      services.authelia.instances.nas.users = {
        excluded.enable = true;
        portal-only = {
          enable = true;
          groups = [ "apiKeyManagement" ];
        };
        music-only = {
          enable = true;
          groups = [ "suboxide" ];
        };
      };
      environment.etc."locale-fixture".source = pkgs.mkAutheliaLocales fixtureTranslations;

      # Disposable TLS and music; no live ACME, secrets or media are used.
      security.pki.certificateFiles = [ "${tls}/ca.pem" ];
      security.acme.certs = lib.mkForce { };
      users.groups.acme = { };
      services.nginx.virtualHosts."home.shved.org" = {
        useACMEHost = lib.mkForce null;
        sslCertificate = "/run/test-tls/cert.pem";
        sslCertificateKey = "/run/test-tls/key.pem";
      };
      services.feishin.nginx.virtualHost = {
        useACMEHost = lib.mkForce null;
        sslCertificate = "/run/test-tls/cert.pem";
        sslCertificateKey = "/run/test-tls/key.pem";
      };
      systemd.services.test-tls = {
        requiredBy = [ "nginx.service" ];
        before = [ "nginx.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          RuntimeDirectory = "test-tls";
          User = "nginx";
          Group = "nginx";
          UMask = "0077";
        };
        script = ''
          cp ${tls}/{cert,key}.pem /run/test-tls/
        '';
      };
      systemd.services.api-key-generator.environment = {
        SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
      };
      systemd.tmpfiles.rules = [
        "d /media/Music2 0750 navidrome navidrome -"
        "C /media/Music2/test.flac 0640 navidrome navidrome - ${music}"
      ];
      environment.etc."nas-portal.py".source = ./nas-portal.py;
      environment.etc."nas-music-browser.py".source = ./nas-music-browser.py;
      environment.etc."nas-test-ca.pem".source = "${tls}/ca.pem";
      environment.variables = {
        SSO_CHROMIUM = lib.getExe pkgs.chromium;
        NODE_EXTRA_CA_CERTS = "/etc/nas-test-ca.pem";
      };
      environment.systemPackages = [
        pkgs.yq-go
        pkgs.chromium
        pkgs.nssTools
        (pkgs.python3.withPackages (ps: [
          ps.requests
          ps.playwright
        ]))
      ];
    };

  testScript = { nodes }: ''
    import json
    import re
    import shlex
    from urllib.parse import urljoin

    def fixture_locale(language):
        return json.loads(machine.succeed(
            f"cat /etc/locale-fixture/locales/{language}/portal.json"
        ))

    machine.start()
    machine.wait_for_unit("authelia-nas.service")
    machine.wait_for_open_port(9092)
    machine.wait_for_unit("nginx.service")
    machine.wait_for_open_port(443)
    machine.wait_for_open_port(8443)

    for origin in ("https://music.shved.org", "https://music.shved.org:8443"):
        music_html = machine.succeed("curl -fsS " + origin + "/")
        assert "Feishin" in music_html, music_html
        settings = machine.succeed("curl -fsS " + origin + "/settings.js")
        assert 'window.SERVER_TYPE = "subsonic";' in settings, settings
        assert 'window.SERVER_URL = "https://music.shved.org";' in settings
        assert 'window.SERVER_LOCK = "true";' in settings
        assert 'window.PORTAL_URL = "https://home.shved.org/keys";' in settings
        settings_headers = machine.succeed("curl -fsSI " + origin + "/settings.js")
        assert "cache-control: no-store" in settings_headers.lower()
        deep_link = machine.succeed("curl -fsS " + origin + "/albums")
        assert deep_link == music_html
        music_assets = re.findall(r'(?:src|href)="([^"]+)"', music_html)
        music_assets = [path for path in music_assets
                        if path.endswith((".js", ".css"))
                        and path != "/settings.js"]
        assert music_assets, music_html
        for path in music_assets:
            asset = urljoin(origin + "/", path)
            machine.succeed("curl -fsS " + shlex.quote(asset) + " >/dev/null")

    fixture = fixture_locale("en")
    quoted = 'Quoted "name" and literal $(printf unexpected)'
    assert fixture["Username"] == quoted
    assert fixture["Password"] == "line one\nline two"
    for language in ("ru", "ru-RU"):
        fixture = fixture_locale(language)
        assert fixture["Username"] == "Имя из фикстуры"
        assert fixture["Password"] == "Пароль"

    redirect = machine.succeed("curl -sSI http://home.shved.org/auth")
    assert "Location: https://home.shved.org/auth" in redirect
    base = "curl -kfsSL https://home.shved.org"
    html = machine.succeed(base + "/auth")
    assert "<html" in html.lower(), html
    assert "<html" in machine.succeed(base + "/auth/").lower()
    health = json.loads(machine.succeed(base + "/auth/api/health"))
    assert health["status"] == "OK"
    base_tag = re.search(r'<base href="([^"]+)"', html)
    assert base_tag, html
    document_base = base_tag.group(1)
    assert document_base == "https://home.shved.org/auth/"
    assets = re.findall(r'(?:src|href)="([^"]+)"', html)
    assets = [urljoin(document_base, path) for path in assets
              if path.endswith((".js", ".css"))]
    assert assets, html
    assert assets[0].startswith(document_base)
    machine.succeed("curl -kfsSL " + assets[0] + " >/dev/null")
    external = "curl -kfsSL https://home.shved.org:8443"
    assert "<html" in machine.succeed(external + "/auth").lower()
    health = json.loads(machine.succeed(external + "/auth/api/health"))
    assert health["status"] == "OK"
    asset = assets[0].replace("home.shved.org/", "home.shved.org:8443/", 1)
    machine.succeed("curl -kfsSL " + asset + " >/dev/null")

    key = "An email has been sent to your address to complete the process"
    russian = "Ты знаешь, к кому идти дальше."
    for language, expected in (
        ("en", "You know khom to ask for next."),
        ("ru", russian),
        ("ru-RU", russian),
    ):
        translations = json.loads(machine.succeed(
            base + f"/auth/locales/{language}/portal.json"
        ))
        assert translations[key] == expected
        if language != "en":
            assert translations["Username"] == "Имя пользователя"

    locales = json.loads(machine.succeed(base + "/auth/locales"))
    assert {item["locale"] for item in locales["data"]["languages"]} == {
        "en", "ru", "ru-RU"
    }
    status = machine.succeed(
        "curl -ksS -o /dev/null -w '%{http_code}' "
        "https://home.shved.org/auth/locales/fr-FR/portal.json"
    )
    assert status == "404"

    users = json.loads(machine.succeed(
        "yq -o=json . /var/lib/authelia-nas/users.yaml"
    ))["users"]
    assert set(users) == set(${builtins.toJSON (builtins.attrNames nodes.machine.services.authelia.instances.nas.users)})
    user = users["resident"]
    assert user["displayname"] == "NAS Resident"
    assert user["email"] == "resident@example.test"
    assert user["groups"] == ["admin", "apiKeyManagement", "suboxide"]
    assert user["disabled"] is False
    assert user["password"]

    # Install only disposable passwords into the actual managed runtime file.
    password = (
        "$argon2id$v=19$m=65536,t=3,p=4$2ohUAfh9yetl+utr4tLcCQ$"
        "AsXx0VlwjvNnCsa70u4HKZvFkC8Gwajr2pHGKcND/xs"
    )
    machine.succeed(
        "yq -i " + shlex.quote('.users[].password = "' + password + '"')
        + " /var/lib/authelia-nas/users.yaml"
    )
    state = "/var/lib/authelia-nas/"
    secrets = [
        state + "oidc-signing.pem",
        state + "oidc-hmac.secret",
        state + "oidc-clients/client-api-key-generator/secret",
        state + "oidc-clients/client-api-key-generator/digest",
    ]
    checksum = "sha256sum " + " ".join(secrets)
    original = machine.succeed(checksum)
    discovery = json.loads(machine.succeed(
        "curl -fsS https://home.shved.org/auth/"
        ".well-known/openid-configuration"
    ))
    assert discovery["issuer"] == "https://home.shved.org/auth", discovery
    machine.succeed("systemctl restart authelia-nas api-key-generator")
    machine.wait_for_open_port(8080, timeout=60)
    assert machine.succeed(checksum) == original
    machine.fail("runuser -u navidrome -- cat " + secrets[2])

    machine.wait_for_unit("suboxide.service")
    suboxide = "runuser -u navidrome -- suboxide "
    machine.succeed(suboxide + "folder add --name Test --path /media/Music2")
    machine.succeed(suboxide + "scan")
    machine.succeed("python /etc/nas-portal.py", timeout=300)
    machine.succeed("mkdir -p /root/.pki/nssdb")
    machine.succeed("certutil -N --empty-password -d sql:/root/.pki/nssdb")
    machine.succeed(
        "certutil -A -n nas-test-ca -t 'C,,' -d sql:/root/.pki/nssdb "
        "-i /etc/nas-test-ca.pem"
    )
    machine.succeed("python /etc/nas-music-browser.py", timeout=600)

    machine.succeed("systemctl restart authelia-nas")
    machine.wait_for_open_port(8080, timeout=30)
    redirect = machine.succeed("curl -fsSI http://127.0.0.1:8080/keys/")
    assert "/keys/auth/login" in redirect, redirect
    assert machine.succeed(checksum) == original
    for origin in ("https://music.shved.org", "https://music.shved.org:8443"):
        response = machine.succeed(
            "curl -fsSG " + origin + "/rest/ping "
            "--data-urlencode apiKey@/tmp/nas-portal-key "
            "--data f=json --data v=1.16.1 --data c=nas-integration"
        )
        assert json.loads(response)["subsonic-response"]["status"] == "ok"
  '';
}
