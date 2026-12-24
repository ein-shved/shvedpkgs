{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.opencode;
in
{
  options.services.opencode = {
    enable = lib.mkEnableOption "OpenCode with locally available MCP servers";
    package = lib.mkPackageOption pkgs "opencode" { };
    mcpPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "MCP server packages installed alongside OpenCode.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ] ++ cfg.mcpPackages;
  };
}
