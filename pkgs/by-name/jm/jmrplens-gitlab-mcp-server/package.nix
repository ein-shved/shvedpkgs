{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  versionCheckHook,
}:
let
  sources = {
    x86_64-linux = {
      platform = "linux-amd64";
      hash = "sha256-UE343LsjdGgomGE05mrY+BsKqqtxwu/2Eh/iSUU7nLk=";
    };
    aarch64-linux = {
      platform = "linux-arm64";
      hash = "sha256-FV3hr4rZMFCxCvfLH628x2aONMW1sQ0X7LNX5c9Y11w=";
    };
    x86_64-darwin = {
      platform = "darwin-amd64";
      hash = "sha256-V6BqZIatQrBxZufzlY465zvxFzxx2kq2zKc1XNqMUP4=";
    };
    aarch64-darwin = {
      platform = "darwin-arm64";
      hash = "sha256-bjND9hTuH1t2Kc2/voLez3rlxyGOWKcbaG+1KX6c9kE=";
    };
  };
  source = sources.${stdenvNoCC.hostPlatform.system};
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "jmrplens-gitlab-mcp-server";
  version = "3.10.1";

  # Upstream distributes the same native binary through npm and PyPI.
  # Use it directly: this release requires a newer Go than our pinned nixpkgs.
  src = fetchurl {
    url = "https://github.com/jmrplens/gitlab-mcp-server/releases/download/v${finalAttrs.version}/gitlab-mcp-server-${source.platform}";
    inherit (source) hash;
  };
  dontUnpack = true;
  dontStrip = true;
  nativeBuildInputs = lib.optional stdenvNoCC.hostPlatform.isLinux autoPatchelfHook;

  installPhase = ''
    runHook preInstall
    install -Dm755 "$src" "$out/bin/gitlab-mcp-server"
    ln -s gitlab-mcp-server "$out/bin/jmrplens-gitlab-mcp-server"
    runHook postInstall
  '';

  doInstallCheck = stdenvNoCC.buildPlatform.canExecute stdenvNoCC.hostPlatform;
  nativeInstallCheckInputs = [ versionCheckHook ];
  versionCheckProgramArg = "--version";

  meta = {
    description = "GitLab MCP server with dynamic action discovery by jmrplens";
    homepage = "https://github.com/jmrplens/gitlab-mcp-server";
    license = lib.licenses.mit;
    mainProgram = "gitlab-mcp-server";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames sources;
  };
})
