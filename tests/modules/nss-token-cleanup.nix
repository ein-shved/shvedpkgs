{ testers, nss }:
testers.runNixOSTest {
  name = "nss-token-cleanup";
  nodes.machine = { config, lib, ... }: {
    imports = [
      ../../config/default.nix
      ../../config/security/nss-tokens
    ];
    user.name = "tester";
    home.enable = true;
    hardware.isGraphic = true;
    kl.enable = true;
    kl.trust.enable = false;
    kl.nss.certificates.enable = false;
    environment.systemPackages = [ nss.tools ];
    environment.etc."nss-token-fixture".text = ''

      library=/unavailable/libeToken.so
      name=eToken

      library=/unavailable/librtpkcs11ecp.so
      name=Rutoken PKCS11

      library=/unrelated/libeToken.so
      name=Another eToken

      library=${nss}/lib/libnssckbi.so
      name=Root Certs
      NSS=trustOrder=100
    '';
    assertions = [
      {
        assertion =
          !config.kl.nss.tokens.enable
          && !config.services.klvpn.enable
          && !config.services.pcscd.enable
          && !(config.hm.home.activation ? installNssDbKeys)
          && config.hm.home.activation.removeNssTokenModules.after == [ "writeBoundary" ]
          && lib.all (step: builtins.elem step config.hm.home.activation.removeNssTokenModules.before) [
            "mergeMzNssDb"
            "installNssDbCerts"
          ];
        message = "Graphical KL policy leaves smartcards disabled and removes old registrations before NSS is used";
      }
    ];
  };
  testScript = { nodes }: ''
    start_all()
    machine.wait_for_unit("home-manager-tester.service")

    with subtest("Activation does not create an absent NSS database"):
        machine.succeed("test ! -e /home/tester/.pki/nssdb")

    database = "/home/tester/.pki/nssdb"
    modules = f"{database}/pkcs11.txt"
    backup = f"{modules}.before-smartcard-cleanup"
    machine.succeed(f"install -d -o tester -g users -m 700 {database}")
    machine.succeed(f"su - tester -c 'certutil -N --empty-password -d sql:{database}'")
    internal_module = machine.succeed(f"cat {modules}")
    machine.succeed(f"cat /etc/nss-token-fixture >> {modules}")
    machine.succeed(f"chmod 600 {modules}")
    original = machine.succeed(f"cat {modules}")
    hashes = machine.succeed(f"sha256sum {database}/cert9.db {database}/key4.db")
    metadata = machine.succeed(f"stat -Lc '%i:%a:%U' {modules}")
    machine.succeed(f"su - tester -c 'cd {database} && mv pkcs11.txt modules && ln -s modules pkcs11.txt && ln modules shared-profile'")

    with subtest("Dry-run preserves existing registrations"):
        machine.succeed("su - tester -c 'DRY_RUN=1 ${nodes.machine.hm.home.activationPackage}/activate'")
        assert machine.succeed(f"cat {modules}") == original
        machine.succeed(f"test ! -e {backup}")

    with subtest("Home Manager removes only managed token modules"):
        machine.succeed("systemctl restart home-manager-tester.service")
        cleaned = machine.succeed(f"cat {modules}")
        assert "name=eToken" not in cleaned.splitlines()
        assert "name=Rutoken PKCS11" not in cleaned.splitlines()
        assert internal_module.strip() in cleaned
        for line in ["name=Another eToken", "library=/unrelated/libeToken.so", "name=Root Certs", "NSS=trustOrder=100"]:
            assert line in cleaned.splitlines()
        assert machine.succeed(f"cat {backup}") == original
        assert machine.succeed(f"stat -Lc '%i:%a:%U' {modules}") == metadata
        assert machine.succeed(f"sha256sum {database}/cert9.db {database}/key4.db") == hashes
        machine.succeed(f"test -L {modules} && test {modules} -ef {database}/shared-profile")
        machine.succeed(f"test $(stat -c '%a:%U' {backup}) = 600:tester")

    with subtest("Repeated activation preserves the database and backup"):
        machine.succeed("systemctl restart home-manager-tester.service")
        assert machine.succeed(f"cat {modules}") == cleaned
        assert machine.succeed(f"cat {backup}") == original

    with subtest("Later cleanup keeps the first backup"):
        machine.succeed(f"echo 'library=/unavailable/libeToken.so' >> {modules}")
        machine.succeed(f"echo 'name=eToken' >> {modules}")
        machine.succeed("systemctl restart home-manager-tester.service")
        assert machine.succeed(f"cat {modules}") == cleaned
        assert machine.succeed(f"cat {backup}") == original
  '';
}
