{ lib, pkgsUnstable }:
let
  ps = import ./python-packages.nix { inherit lib pkgsUnstable; };
in
ps.buildPythonApplication (finalAttrs: {
  pname = "mcp-atlassian";
  version = "0.24.11";
  pyproject = true;

  src = pkgsUnstable.fetchPypi {
    pname = "mcp_atlassian";
    inherit (finalAttrs) version;
    hash = "sha256-NeqU758u7pF5w+FkOBcO/FKzOyZuRxhb0SGHGG+3r5k=";
  };
  env.UV_DYNAMIC_VERSIONING_BYPASS = finalAttrs.version;
  build-system = [
    ps.hatchling
    ps.uv-dynamic-versioning
  ];
  # Upstream lists development type stubs as runtime dependencies.
  pythonRemoveDeps = [
    "types-cachetools"
    "types-python-dateutil"
  ];
  dependencies = with ps; [
    anyio
    atlassian-python-api
    beautifulsoup4
    cachetools
    click
    cryptography
    fakeredis
    fastmcp
    httpx
    keyring
    markdown-to-confluence
    markdown
    markdownify
    mcp
    pydantic
    pymdown-extensions
    python-dateutil
    python-dotenv
    requests
    pysocks
    starlette
    thefuzz
    trio
    truststore
    unidecode
    urllib3
    uvicorn
  ];

  nativeCheckInputs = [
    ps.pytestCheckHook
    ps.pytest-asyncio
    pkgsUnstable.writableTmpDirAsHomeHook
  ];
  pytestFlags = [
    "tests/unit/preprocessing"
    "tests/unit/models"
  ];
  pythonImportsCheck = [ "mcp_atlassian.servers.main" ];

  meta = {
    description = "MCP server for Atlassian Jira and Confluence";
    homepage = "https://github.com/sooperset/mcp-atlassian";
    license = lib.licenses.mit;
    mainProgram = "mcp-atlassian";
  };
})
