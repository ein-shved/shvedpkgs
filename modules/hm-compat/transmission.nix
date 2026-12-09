{ lib, ... }:
{
  home.activation.transmission-daemon = lib.mkForce "";
}
