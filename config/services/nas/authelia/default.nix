{
  config,
  lib,
  pkgs,
  ...
}:
let
  state = "/var/lib/authelia-nas";
  domain = "home.shved.org";
  assets =
    (pkgs.mkAutheliaLocales.override {
      authelia = config.services.authelia.instances.nas.package;
    })
      {
        "An email has been sent to your address to complete the process" = {
          en = "You know khom to ask for next.";
          ru = "Ты знаешь, к кому идти дальше.";
        };
      };
in
{
  config = lib.mkIf config.hardware.isNas {
    assertions = [
      {
        assertion = config.user.mail != null && config.user.mail != "";
        message = "NAS authentication requires a nonempty user.mail.";
      }
    ];

    services.authelia.instances.nas = {
      enable = true;
      package = pkgs.authelia.overrideAttrs (old: {
        postPatch = old.postPatch + ''
          find internal/server/locales -mindepth 1 -maxdepth 1 -type d \
            ! -name en ! -name ru-RU -exec rm -r -- {} +
        '';
      });
      secrets.generate.enable = true;
      settings = {
        server.address = "tcp://127.0.0.1:9092/auth";
        server.asset_path = assets;
        access_control.default_policy = "one_factor";
        session.cookies = [
          {
            inherit domain;
            authelia_url = "https://${domain}/auth";
          }
        ];
        storage.local.path = "${state}/storage.sqlite3";
        notifier.filesystem.filename = "${state}/notifications.txt";
      };
    };
  };
}
