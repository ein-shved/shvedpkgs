{
  buildNpmPackage,
  fetchFromGitHub,
  lib,
}:
buildNpmPackage (finalAttrs: {
  pname = "mcp-gitlab";
  version = "3.5.0";

  src = fetchFromGitHub {
    owner = "zereight";
    repo = "gitlab-mcp";
    tag = "v${finalAttrs.version}";
    hash = "sha256-VeF1FmXCfl+V9lpWIfc+a2w2PEA8FYePDjYC1MhUA7o=";
  };
  npmDepsHash = "sha256-ladlmSKI1DqWPJaTirCRhBagpWc8BXXIqzZEPvEIIvQ=";
  npmFlags = [ "--ignore-scripts" ];

  meta = {
    description = "MCP server for GitLab projects, merge requests, issues and pipelines";
    homepage = "https://github.com/zereight/gitlab-mcp";
    license = lib.licenses.mit;
    mainProgram = "mcp-gitlab";
  };
})
