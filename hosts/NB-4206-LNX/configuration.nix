{
  imports = [ ./desktop ];

  user.name = "y.shvedov@corp.1440.space";
  user.home = "/home/corp.1440.space/y.shvedov";
  networking.hostName = "NB-4206-LNX";
  system.stateVersion = "26.05";
  hardware = {
    isGraphic = true;
    isLaptop = true;
    isDevelopment = true;
  };
  programs.nixos-cli.enable = true;
  hm = {
    home.emptyActivationPath = false;
    home.bootstrap = {
      enable = true;
      debianIntegration = true;
    };
  };
}
