{ testers, lib }:
testers.runNixOSTest {
  name = "suboxide";
  requiredFeatures.kvm = false;
  nodes.machine = {
    imports = [ ../../config/services/suboxide ];
    hardware.isNas = true;
    services.mediaStore = "/media";
    # This smoke test exercises the service, without nginx or external secrets.
    services.nginx.enable = lib.mkForce false;
    users.groups.navidrome = { };
    users.users.navidrome = {
      isSystemUser = true;
      group = "navidrome";
    };
    virtualisation.fileSystems."/media" = {
      device = "tmpfs";
      fsType = "tmpfs";
    };
    systemd.tmpfiles.rules = [ "d /media/Music2 0750 navidrome navidrome -" ];
  };
  testScript = ''
    machine.start()
    machine.wait_for_unit("suboxide.service")
    machine.wait_until_succeeds(
        "curl -fsS 'http://127.0.0.1:4040/rest/ping?f=json&v=1.16.1&c=smoke' "
        "| grep -F 'subsonic-response'"
    )
  '';
}
