{ pkgs, ... }:
{
  services.opencode.mcpPackages = [
    pkgs.mcp-atlassian
    pkgs.mcp-gitlab
    pkgs.jmrplens-gitlab-mcp-server
  ];
}
