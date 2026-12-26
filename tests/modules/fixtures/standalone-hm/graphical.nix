{ lib, ... }:
{
  hardware = {
    isLaptop = true;
    isGraphic = true;
    isDevelopment = true;
  };
  system.stateVersion = "26.05";
  hm.home.stateVersion = "25.11";

  user = {
    name = lib.mkForce "fixture";
    home = lib.mkForce "/home/fixture";
    humanName = lib.mkForce "Fixture";
    mail = lib.mkForce "fixture@example.invalid";
  };
}
