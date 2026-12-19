{ testers, lib }:
let
  state = "/var/lib/authelia-smoke";
  clientDirectory = "${state}/oidc-clients/client-fixture";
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
          oidcHmacSecretFile = "${state}/selected-hmac.secret";
          generate = {
            enable = true;
            oidcClients = {
              fixture = null;
              explicit = "${state}/custom-client";
            };
          };
        };
        settings = {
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
          identity_providers.oidc.clients = [
            {
              client_id = "fixture";
              client_secret = ''{{ secret "${clientDirectory}/digest" }}'';
              authorization_policy = "one_factor";
              redirect_uris = [ "https://client.example.test/callback" ];
            }
          ];
        };
      };
      services.authelia.instances.ungenerated = {
        enable = true;
        secrets = {
          manual = true;
          oidcHmacSecretFile = "/var/lib/authelia-ungenerated/hmac";
          oidcIssuerPrivateKeyFile = "/var/lib/authelia-ungenerated/signing";
          generate.oidcClients.fixture = "/var/lib/authelia-ungenerated/client";
        };
      };
      services.authelia.instances.disabled = {
        enable = false;
        secrets = {
          manual = true;
          generate.enable = true;
          generate.oidcClients.fixture = "/var/lib/authelia-disabled/client";
          oidcHmacSecretFile = "/var/lib/authelia-disabled/hmac";
          oidcIssuerPrivateKeyFile = "/var/lib/authelia-disabled/signing";
        };
      };
      # Start explicitly so the driver observes the missing initial database.
      systemd.services.authelia-smoke.wantedBy = lib.mkForce [ ];
      systemd.services.authelia-ungenerated.wantedBy = lib.mkForce [ ];
    };

  testScript = ''
    import json

    database = "${state}/users.yaml"
    base_secrets = ["${state}/jwt.secret", "${state}/storage.secret"]
    oidc_keys = ["${state}/selected-hmac.secret", "${state}/oidc-signing.pem"]
    client_directory = "${clientDirectory}"
    explicit_directory = "${state}/custom-client"
    secret_files = base_secrets + oidc_keys + [
        client_directory + "/secret", client_directory + "/digest",
        explicit_directory + "/secret", explicit_directory + "/digest",
    ]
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
    # Configured OIDC inputs do not activate a disabled generator or instance.
    machine.fail("test -e /var/lib/authelia-disabled")
    machine.fail("systemctl start authelia-ungenerated.service")
    machine.succeed("systemctl stop authelia-ungenerated.service")
    for path in ("hmac", "signing", "client"):
        machine.fail("test -e /var/lib/authelia-ungenerated/" + path)
    machine.fail(f"test -e {database}")
    for path in secret_files:
        machine.fail(f"test -e {path}")
    machine.succeed("systemctl start authelia-smoke.service")
    machine.wait_for_unit("authelia-smoke.service")
    machine.wait_for_open_port(9091)
    password = read_user()
    fingerprints = read_secrets()
    machine.fail("test -e ${state}/oidc-hmac.secret")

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

    # Adding OIDC to an existing SQLite instance must not need new base keys.
    machine.succeed("systemctl stop authelia-smoke.service")
    base_before = machine.succeed("sha256sum " + " ".join(base_secrets))
    machine.succeed("rm " + " ".join(oidc_keys))
    machine.succeed("rm -r " + client_directory)
    machine.succeed("test -s ${state}/storage.sqlite3")
    machine.succeed("systemctl start authelia-smoke.service")
    machine.wait_for_open_port(9091)
    assert machine.succeed("sha256sum " + " ".join(base_secrets)) == base_before
    assert read_user() == password
    added = read_secrets()
    machine.succeed("systemctl restart authelia-smoke.service")
    machine.wait_for_open_port(9091)
    assert read_secrets() == added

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
