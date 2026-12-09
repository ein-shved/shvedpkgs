{ testers }:
testers.runNixOSTest {
  name = "home-manager-user-packages";
  nodes.machine =
    { config, lib, pkgs, ... }:
    {
      imports = [ ../../hosts/tests/vm/configuration.nix ];
      # Keep the shared VM policy, but run this fixture without SDL or OpenGL.
      options.virtualisation.qemu.options = lib.mkOption {
        apply = lib.filter (
          option:
          !(builtins.elem option [
            "-device virtio-vga-gl"
            "-display sdl,gl=on,show-cursor=off"
          ])
        );
      };
      config = {
        virtualisation.graphics = false;
        user.name = "tester";
        home.enable = true;
        hm = {
          programs.bash.enable = true;
          home.packages = [ pkgs.hello ];
          home.sessionVariables.HM_USER_PACKAGES = "available";
          home.file."user-packages-marker".text = "available";
        };
        assertions = [
          {
            assertion =
              config.home-manager.useUserPackages
              && config.hm.submoduleSupport.externalPackageInstall
              && config.hm.home.profileDirectory == "/etc/profiles/per-user/tester";
            message = "The shared VM installs Home Manager packages through the NixOS user profile";
          }
        ];
      };
    };
  testScript = ''
    def check_home():
        machine.succeed("test -x /etc/profiles/per-user/tester/bin/hello")
        machine.succeed("su - tester -c hello | grep -Fx 'Hello, world!'")
        machine.succeed("su - tester -c 'printenv HM_USER_PACKAGES' | grep -Fx available")
        machine.succeed("su - tester -c 'cat ~/user-packages-marker' | grep -Fx available")

    start_all()
    machine.wait_for_unit("home-manager-tester.service")
    check_home()
    machine.succeed("systemctl restart home-manager-tester.service")
    machine.wait_for_unit("home-manager-tester.service")
    check_home()
  '';
}
