{
  buildNpmPackage,
  fetchFromGitHub,
  lib,
}:
buildNpmPackage {
  pname = "steam-games-mcp";
  version = "0.18.0";

  src = fetchFromGitHub {
    owner = "Grinv";
    repo = "steam-games-mcp";
    tag = "v0.18.0";
    hash = "sha256-GTQcWryWYm/MZ13S6WA0plKEuwe0PY/8284aHOAfXf4=";
  };
  patches = [ ./e2e-cache-clock.patch ];

  npmDepsHash = "sha256-SRNCbPZT4ArovzNYvXpkpXNIfOlut+QKXPfRUlqvn+Y=";
  npmFlags = [ "--ignore-scripts" ];

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    npm test
    runHook postCheck
  '';

  meta = {
    description = "Read-only Steam MCP server for store data, libraries and achievements";
    homepage = "https://github.com/Grinv/steam-games-mcp";
    license = lib.licenses.mit;
    mainProgram = "steam-games-mcp";
  };
}
