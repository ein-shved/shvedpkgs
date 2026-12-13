{
  config,
  lib,
  pkgs,
  ...
}:
let
  cleanup = pkgs.writeShellApplication {
    name = "remove-nss-token-modules";
    runtimeInputs = with pkgs; [
      coreutils
      gawk
      gnugrep
    ];
    text = builtins.readFile ./remove-nss-token-modules.sh;
  };
in
{
  # Disabling token registration does not remove modules from existing NSS databases.
  hm.home.activation.removeNssTokenModules = lib.mkIf (!config.kl.nss.tokens.enable) (
    lib.hm.dag.entryBetween [ "mergeMzNssDb" "installNssDbCerts" ] [ "writeBoundary" ] ''
      run ${lib.getExe cleanup} "$HOME/.pki/nssdb/pkcs11.txt"
    ''
  );
}
