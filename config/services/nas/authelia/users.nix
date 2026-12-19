{ config, lib, ... }:
{
  services.authelia.instances.nas = lib.mkIf config.hardware.isNas {
    groups = [
      "admin"
      "apiKeyManagement"
      "suboxide"
    ];
    users.${config.user.name} = {
      enable = true;
      displayname = config.user.humanName;
      email = config.user.mail;
      groups = [
        "admin"
        "apiKeyManagement"
        "suboxide"
      ];
    };
  };
}
