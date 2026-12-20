{ config, lib, ... }:
{
  services.authelia.instances.nas = lib.mkIf config.hardware.isNas {
    groups = [
      "admin"
      "apiKeyManagement"
      "suboxide"
    ];
    users = {
      ${config.user.name} = {
        enable = true;
        displayname = config.user.humanName;
        email = config.user.mail;
        groups = [
          "admin"
          "apiKeyManagement"
          "suboxide"
        ];
      };
      bmaxaa = {
        enable = true;
        displayname = "Maria Balashova";
        email = "bmaxaa@gmail.com";
        groups = [
          "apiKeyManagement"
          "suboxide"
        ];
      };
      alukin = {
        enable = true;
        displayname = "Anton Lukin";
        email = "idontgiveashit@gmail.com";
        groups = [
          "apiKeyManagement"
          "suboxide"
        ];
      };
      dlukina = {
        enable = true;
        displayname = "Daria Lukina";
        email = "idontgiveashit@gmail.com";
        groups = [
          "apiKeyManagement"
          "suboxide"
        ];
      };
    };
  };
}
