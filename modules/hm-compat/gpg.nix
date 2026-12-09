{
  osConfig,
  lib,
  pkgs,
  ...
}:
let
  cfg = osConfig.programs.gnupg;
in
{
  programs.gpg = lib.mkIf cfg.agent.enable {
    enable = true;
    package = cfg.package;
  };
  home.packages = lib.optionals (
    cfg.agent.enable && lib.elem "gnome3" (cfg.agent.pinentryPackage.flavors or [ ])
  ) [ pkgs.gcr ];
  services.gpg-agent = lib.mkIf cfg.agent.enable {
    enable = true;
    enableSshSupport = cfg.agent.enableSSHSupport;
    inherit (cfg.agent) enableExtraSocket;
    # The source settings already contain the computed pinentry-program.
    pinentry.package = null;
    extraConfig = lib.generators.toKeyValue {
      mkKeyValue = lib.generators.mkKeyValueDefault { } " ";
    } cfg.agent.settings;
  };
  systemd.user.sockets.gpg-agent-browser =
    lib.mkIf (cfg.agent.enable && cfg.agent.enableBrowserSocket)
      {
        Socket = {
          ListenStream = "%t/gnupg/S.gpg-agent.browser";
          FileDescriptorName = "browser";
          Service = "gpg-agent.service";
          SocketMode = "0600";
          DirectoryMode = "0700";
        };
        Install.WantedBy = [ "sockets.target" ];
      };
}
