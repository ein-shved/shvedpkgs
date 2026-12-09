{ lib, pkgs, ... }:
{
  environment.systemPackages = lib.mkMerge [
    (lib.mkBefore [ (pkgs.hello.overrideAttrs { pname = "assembly-first"; }) ])
    [ (pkgs.hello.overrideAttrs { pname = "assembly-normal"; }) ]
    (lib.mkAfter [ (pkgs.hello.overrideAttrs { pname = "assembly-last"; }) ])
  ];
}
