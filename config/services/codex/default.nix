{
  config,
  lib,
  pkgs,
  ...
}:
{
  services.codex = lib.mkMerge [
    {
      requirements.default_permissions = "workspace-git";
      requirements.features.network_proxy = true;
      requirements.allowed_permission_profiles = {
        workspace-git = true;
        ":read-only" = true;
      };
      requirements.permissions.workspace-git = {
        extends = ":workspace";
        filesystem.":workspace_roots".".git" = "write";
        network = {
          enabled = true;
          # Linux proxy mode needs a global native AF_UNIX grant.
          # Per-path socket rules do not restrict this grant.
          dangerously_allow_all_unix_sockets = true;
          domains."*" = "allow";
          allow_local_binding = true;
        };
      };
      requirements.permissions.filesystem.deny_read = [
        "~/.ssh"
        "~/.gnupg"
        "~/.aws"
        # Codex grants read access to ~/.codex/tmp/arg0-*/ at startup.
        # A managed denial of its parent makes that grant invalid.
        "~/.codex/config.toml"
        "~/.codex/auth.json"
        "~/.codex/.credentials.json"
        "~/.codex/.env"
        "~/.codex/secrets"
        "~/.codex/history.jsonl"
        "~/.codex/session_index.jsonl"
        "~/.codex/sessions"
        "~/.codex/archived_sessions"
        "~/.codex/shell_snapshots"
        "~/.codex/log"
        "~/.codex/*.sqlite*"
        "~/.config"
        "~/.cache"
        "~/.local"
        "/etc/ssh"
        "/run/agenix.d"
        # TODO: remove after fix https://github.com/openai/codex/issues/40433
        # "/var/lib/acme"
      ];
      settings = {
        model_reasoning_effort = "xhigh";
        tui.vim_mode_default = true;
        tui.status_line = [
          "thread-name"
          "project-name"
          "git-branch"
          "five-hour-limit"
          "weekly-limit"
          "used-tokens"
          "model-with-reasoning"
        ];
      };
    }
    (lib.mkIf (config.services.codex.enable && config.environment.printing3d.enable) {
      settings.mcp_servers.freecad = {
        command = lib.mkDefault (lib.getExe pkgs.freecad-mcp);
        args = lib.mkDefault [
          "--host"
          "127.0.0.1"
        ];
      };
      settings.mcp_servers.prusaslicer = {
        command = lib.mkDefault (lib.getExe pkgs.mcp-3d-printer-server);
        env = {
          MCP_TRANSPORT = lib.mkDefault "stdio";
          SLICER_TYPE = lib.mkDefault "prusaslicer";
          SLICER_PATH = lib.mkDefault (lib.getExe' pkgs.prusa-slicer "prusa-slicer");
        };
      };
    })
    (lib.mkIf (config.services.codex.enable && config.programs.steam.enable) {
      settings.mcp_servers.steam = {
        command = lib.getExe pkgs.steam-games-mcp;
        # Store tools work without credentials; player tools can use these at runtime.
        env_vars = [
          "STEAM_API_KEY"
          "STEAM_ID"
          "STEAM_COUNTRY"
          "STEAM_LANGUAGE"
        ];
      };
    })
    (lib.mkIf config.hardware.isDevelopment {
      enable = true;
      remoteControl.enable = true;
      user = config.user.name;
      package = pkgs.codex;
    })
  ];
}
