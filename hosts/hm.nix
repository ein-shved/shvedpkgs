{
  testHm.configs = [
    {
      user.name = "user";
      networking.hostName = "testHm";
      system.stateVersion = "26.05";
      hardware.isGraphic = true;
      programs.nixos-cli.enable = true;
      hm = {
        home.emptyActivationPath = false;
        home.bootstrap = {
          enable = true;
          debianIntegration = true;
        };
      };
    }
  ];
  NB-4206-LNX.configs = [ ./NB-4206-LNX/configuration.nix ];
}
