# OpenCode and collaboration MCP servers

Enable on a chosen NixOS or standalone Home Manager host with:

```nix
services.opencode.enable = true;
```

The host receives these commands:

- `opencode`
- `mcp-atlassian` (Jira and Confluence)
- `mcp-gitlab` ([zereight/gitlab-mcp](https://github.com/zereight/gitlab-mcp))
- `gitlab-mcp-server` ([jmrplens/gitlab-mcp-server](https://github.com/jmrplens/gitlab-mcp-server)),
  also available as `jmrplens-gitlab-mcp-server`

The option defaults to `false`, including on development hosts. No existing
host enables it automatically.

This installs commands only. Configure MCP connections, service URLs and
authentication separately in OpenCode when needed. The module does not write
OpenCode configuration or start a daemon.

`services.opencode.package` selects the OpenCode package;
`services.opencode.mcpPackages` controls the accompanying server packages.
Each MCP package is also available individually as `nix run .#mcp-atlassian`,
`nix run .#mcp-gitlab`, or `nix run .#jmrplens-gitlab-mcp-server`.
