{ testers, lib }:
let
  state = "/var/lib/authelia-smoke";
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
        secrets = {
          generate.enable = true;
          jwtSecretFile = "${state}/jwt.secret";
          storageEncryptionKeyFile = "${state}/storage.secret";
        };
        settings = {
          authentication_backend.file.path = "${state}/users.yaml";
          access_control.default_policy = "one_factor";
          session = {
            cookies = [
              {
                domain = "example.test";
                authelia_url = "https://auth.example.test";
              }
            ];
          };
          storage = {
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
    secret_files = ["${state}/jwt.secret", "${state}/storage.secret"]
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

    def read_secrets():
        for path in secret_files:
            machine.succeed(f"test -s {path}")
            mode = machine.succeed(f"stat -c '%a:%U:%G' {path}").strip()
            assert mode == "600:authelia-smoke:authelia-smoke"
        return machine.succeed("sha256sum " + " ".join(secret_files))

    machine.start()
    machine.wait_for_unit("multi-user.target")
    machine.fail(f"test -e {database}")
    for path in secret_files:
        machine.fail(f"test -e {path}")
    machine.succeed("systemctl start authelia-smoke.service")
    machine.wait_for_unit("authelia-smoke.service")
    machine.wait_for_open_port(9091)
    password = read_user()
    fingerprints = read_secrets()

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
    assert read_secrets() == fingerprints

    machine.succeed("systemctl stop authelia-smoke.service")
    sqlite = "${state}/storage.sqlite3"
    storage_before = machine.succeed(f"sha256sum {sqlite}")
    machine.succeed(f"mv {secret_files[1]} {secret_files[1]}.saved")
    machine.fail("systemctl start authelia-smoke.service")
    machine.succeed("systemctl stop authelia-smoke.service")
    machine.fail(f"test -e {secret_files[1]}")
    jwt = machine.succeed(f"sha256sum {secret_files[0]}").strip()
    assert jwt == fingerprints.splitlines()[0]
    assert machine.succeed(f"sha256sum {sqlite}") == storage_before
  '';
}
