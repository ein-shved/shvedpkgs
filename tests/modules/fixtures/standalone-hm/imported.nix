{
  lib,
  osConfig,
  ...
}:
{
  home.sessionPath = lib.mkMerge [
    (lib.mkBefore [ "/before" ])
    (lib.mkAfter [ "/after" ])
  ];
  home.sessionVariables = {
    IMPORTED_HOME = "yes";
    FUNCTION_HOME = osConfig.user.name;
    PRIORITY = lib.mkForce "forced";
    SOURCE_GRAPH =
      if osConfig ? boot && osConfig ? fileSystems && osConfig.services.openssh.enable then
        "full"
      else
        "incomplete";
    SOURCE_HOME_ENABLE = builtins.toString osConfig.home.enable;
    SOURCE_HM_USERS = builtins.toString (builtins.length (builtins.attrNames osConfig.home-manager.users));
  };
}
