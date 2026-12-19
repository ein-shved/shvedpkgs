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
    {
      imports = [
        ../../config/services/nas/authelia
        ../../config/services/nas/authelia/users.nix
        ../../config/services/nas/nginx
      ];
      hardware.isNas = true;
      user = {
        name = "resident";
        humanName = "NAS Resident";
        mail = "resident@example.test";
      };
      networking.extraHosts = "127.0.0.1 home.shved.org";
      environment.systemPackages = [ pkgs.yq-go ];
      environment.etc."locale-fixture".source =
        pkgs.mkAutheliaLocales fixtureTranslations;

      # Disposable TLS input; this test never contacts ACME or Cloudflare.
      security.acme.certs = lib.mkForce { };
      users.groups.acme = { };
      services.nginx.virtualHosts."home.shved.org" = {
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
          ${lib.getExe pkgs.openssl} req -x509 -newkey rsa:2048 -nodes \
            -keyout /run/test-tls/key.pem -out /run/test-tls/cert.pem \
            -days 1 -subj /CN=home.shved.org
        '';
      };
    };

  testScript = ''
    import json
    import re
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
    assert set(users) == {"resident"}
    user = users["resident"]
    assert user["displayname"] == "NAS Resident"
    assert user["email"] == "resident@example.test"
    assert user["groups"] == ["admin"]
    assert user["disabled"] is False
    assert user["password"]
  '';
}
