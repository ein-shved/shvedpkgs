{
  extensions,
  lib,
  pkgs,
  pkgsUnstable,
}:
let
  evaluate =
    extra:
    (lib.nixosSystem {
      system = pkgs.stdenv.hostPlatform.system;
      specialArgs = { inherit extensions lib pkgsUnstable; };
      modules = extensions.modules ++ [
        ../../config/services/opencode
        {
          system.stateVersion = "26.05";
          user.name = "opencode-tester";
        }
        extra
      ];
    }).config;
  selected = evaluate { services.opencode.enable = true; };
  disabled = evaluate { };
  development = evaluate { hardware.isDevelopment = true; };
  packageNames = cfg: map lib.getName cfg.environment.systemPackages;
  expected = [
    "opencode"
    "mcp-atlassian"
    "mcp-gitlab"
    "jmrplens-gitlab-mcp-server"
  ];
  home =
    (extensions.flake-inputs.self.extendHomes {
      hosts.opencodeProbe.configs = [
        {
          user.name = "opencode-tester";
          networking.hostName = "opencode-probe";
          system.stateVersion = "26.05";
          services.opencode.enable = true;
        }
      ];
    }).homeConfigurations."opencode-tester@opencode-probe";
in
assert lib.all (name: builtins.elem name (packageNames selected)) expected;
assert lib.all
  (
    cfg:
    !cfg.services.opencode.enable && lib.all (name: !(builtins.elem name (packageNames cfg))) expected
  )
  [
    disabled
    development
  ];
assert !(selected.systemd.services ? opencode);
assert !(selected.environment.etc ? "opencode/opencode.json");
assert lib.all (name: builtins.elem name (map lib.getName home.config.home.packages)) expected;
assert !(home.config.xdg.configFile ? "opencode/opencode.json");
pkgs.runCommand "opencode-availability"
  {
    nativeBuildInputs = [
      selected.services.opencode.package
      pkgs.mcp-atlassian
      pkgs.mcp-gitlab
      pkgs.jmrplens-gitlab-mcp-server
      pkgs.python3
    ];
  }
  ''
    export HOME="$TMPDIR/home"
    mkdir -p "$HOME"
    export OPENCODE_DISABLE_MODELS_FETCH=true
    opencode --version
    mcp-atlassian --help >/dev/null
    gitlab-mcp-server --version
    jmrplens-gitlab-mcp-server --version
    python ${./opencode-mcp.py}
    test ! -e "$HOME/.config/opencode/opencode.json"
    touch "$out"
  ''
