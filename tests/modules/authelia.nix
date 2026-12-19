{ testers, lib }:
let
  state = "/var/lib/authelia-smoke";
  secret = "public-authelia-smoke-test-secret";
in
testers.runNixOSTest {
  name = "authelia";
  requiredFeatures.kvm = false;
  nodes.machine =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.yq-go ];
      services.authelia.instances.smoke = {
        enable = true;
        groups = [ "residents" ];
        users.fixture = {
          enable = true;
          displayname = "Fixture User";
          email = "fixture@example.test";
          groups = [ "residents" ];
        };
        # Disposable fixture secrets are intentionally public in this test.
        secrets.manual = true;
        settings = {
          authentication_backend.file.path = "${state}/users.yaml";
          access_control.default_policy = "one_factor";
          identity_validation.reset_password.jwt_secret = secret;
          session = {
            inherit secret;
            cookies = [
              {
                domain = "example.test";
                authelia_url = "https://auth.example.test";
              }
            ];
          };
          storage = {
            encryption_key = secret;
            local.path = "${state}/storage.sqlite3";
          };
          notifier.filesystem.filename = "${state}/notifications.txt";
        };
      };
      # Start explicitly so the driver observes the missing initial database.
      systemd.services.authelia-smoke.wantedBy = lib.mkForce [ ];
    };

  testScript = ''
    import json

    database = "${state}/users.yaml"
    expected = {
        "displayname": "Fixture User",
        "email": "fixture@example.test",
        "groups": ["residents"],
        "disabled": False,
    }

    def read_user():
        users = json.loads(machine.succeed(f"yq -o=json . {database}"))["users"]
        assert set(users) == {"fixture"}
        user = users["fixture"]
        assert {key: user[key] for key in expected} == expected
        assert user["password"]
        mode = machine.succeed(f"stat -c '%a:%U:%G' {database}").strip()
        assert mode == "600:authelia-smoke:authelia-smoke"
        return user["password"]

    machine.start()
    machine.wait_for_unit("multi-user.target")
    machine.fail(f"test -e {database}")
    machine.succeed("systemctl start authelia-smoke.service")
    machine.wait_for_unit("authelia-smoke.service")
    machine.wait_for_open_port(9091)
    password = read_user()

    machine.succeed("systemctl stop authelia-smoke.service")
    mutation = (
        '.users.fixture.displayname = "Runtime Name" | '
        '.users.fixture.groups = ["runtime"] | '
        '.users.undeclared = .users.fixture'
    )
    machine.succeed(
        f"runuser -u authelia-smoke -- yq -i '{mutation}' {database}"
    )
    machine.succeed("systemctl restart authelia-smoke.service")
    machine.wait_for_unit("authelia-smoke.service")
    machine.wait_for_open_port(9091)
    assert read_user() == password
  '';
}
