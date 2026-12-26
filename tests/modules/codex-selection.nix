{
  lib,
  pkgs,
  pkgsUnstable,
  extensions,
}:
let
  evaluate =
    configuration:
    (lib.nixosSystem {
      system = pkgs.stdenv.hostPlatform.system;
      specialArgs = { inherit extensions lib pkgsUnstable; };
      modules = extensions.modules ++ [
        ../../config/services/codex
        { system.stateVersion = "26.05"; }
        configuration
      ];
    }).config;
  unusedService = {
    user = throw "Disabled Codex service evaluated its user";
    home = throw "Disabled Codex service evaluated its home";
    socketPath = throw "Disabled Codex service evaluated its socket";
    remoteControl.enable = throw "Disabled Codex service evaluated remote control";
  };
  disabledConfiguration.services.codex = unusedService // {
    package = throw "Disabled Codex evaluated its package";
    codexHome = throw "Disabled Codex evaluated its state directory";
  };
  sharedConfiguration.services.codex = unusedService // {
    enable = true;
    service.enable = false;
    codexHome = "/home/developer/custom-codex";
  };
  enabledConfiguration = {
    user.name = "developer";
    services.codex = {
      enable = true;
      user = "developer";
    };
  };
  disabled = evaluate disabledConfiguration;
  shared = evaluate sharedConfiguration;
  enabled = evaluate enabledConfiguration;
  incomplete = evaluate { services.codex.enable = true; };
  flake = extensions.flake-inputs.self;
  base = flake.extendAttrs (
    _: previous: {
      defaultHost = "codex-selection";
      hosts.codex-selection = { };
      homes = previous.homes // {
        hosts = { };
      };
    }
  );
  home =
    configuration:
    (base.extendHomes {
      hosts.codex-selection.configs = [
        {
          user.name = "developer";
          networking.hostName = "codex-selection";
          system.stateVersion = "26.05";
        }
        configuration
      ];
    }).homeConfigurations."developer@codex-selection";
  disabledHome = home disabledConfiguration;
  sharedHome = home sharedConfiguration;
  enabledHome = home enabledConfiguration;
  policy = "shvedpkgs/distribution/etc/codex/";
  readme = cfg: cfg.xdg.dataFile."shvedpkgs/distribution/README".text;
  prerequisiteScript = cfg: cfg.home.activation.checkDistributionPrerequisites.data;
  checks = {
    moduleDefaultsOff = !disabled.services.codex.enable;
    serviceDefaultsOn = disabled.services.codex.service.enable && enabled.services.codex.service.enable;
    disabledHasNoEffects =
      !(disabled.systemd.services ? codex)
      && !(disabled.environment.etc ? "codex/config.toml")
      && !(disabled.environment.etc ? "codex/requirements.toml")
      && !(builtins.elem pkgs.codex disabled.environment.systemPackages);
    sharedRetainsPackage = builtins.elem pkgs.codex shared.environment.systemPackages;
    sharedHasNoService = !(shared.systemd.services ? codex);
    enabledService =
      enabled.systemd.services.codex.wantedBy == [ "multi-user.target" ]
      && enabled.systemd.services.codex.serviceConfig.User == "developer"
      && enabled.systemd.services.codex.serviceConfig.Restart == "on-failure";
    enabledRequiresUser =
      !(builtins.tryEval incomplete.systemd.services.codex.serviceConfig.User).success;
    nativeDisabledHasNoEffects =
      !(disabledHome.config.systemd.user.services ? codex)
      && !(disabledHome.config.home.sessionVariables ? CODEX_HOME)
      && !(disabledHome.config.xdg.dataFile ? "${policy}config.toml")
      && !(disabledHome.config.xdg.dataFile ? "${policy}requirements.toml")
      && !(builtins.elem disabledHome.pkgs.codex disabledHome.config.home.packages);
    nativeSharedRetainsPackage = builtins.elem sharedHome.pkgs.codex sharedHome.config.home.packages;
    nativeSharedRetainsState =
      sharedHome.config.home.sessionVariables.CODEX_HOME == "/home/developer/custom-codex";
    nativeSharedHasNoService = !(sharedHome.config.systemd.user.services ? codex);
    nativeSharedEvaluates = (builtins.tryEval sharedHome.activationPackage.drvPath).success;
    nativeDisabledEvaluates = (builtins.tryEval disabledHome.activationPackage.drvPath).success;
    nativeEnabledService =
      enabledHome.config.systemd.user.services.codex.Install.WantedBy == [ "default.target" ]
      && enabledHome.config.systemd.user.services.codex.Service.Restart == "on-failure"
      && !(enabledHome.config.systemd.user.services.codex.Service ? User);
    nativeSharedPolicyInstructions =
      lib.hasInfix "/etc/codex/config.toml" (readme sharedHome.config)
      && lib.hasInfix "requirements.toml" (readme sharedHome.config)
      && !(lib.hasInfix "enable-linger" (readme sharedHome.config))
      && !(lib.hasInfix "restart codex.service" (readme sharedHome.config));
    nativeSharedPolicyChecks =
      lib.hasInfix "/etc/codex/config.toml" (prerequisiteScript sharedHome.config)
      && !(lib.hasInfix "loginctl" (prerequisiteScript sharedHome.config));
    nativeEnabledServicePrerequisites =
      lib.hasInfix "enable-linger" (readme enabledHome.config)
      && lib.hasInfix "restart codex.service" (readme enabledHome.config)
      && lib.hasInfix "loginctl" (prerequisiteScript enabledHome.config);
  };
  failed = builtins.attrNames (lib.filterAttrs (_: passed: !passed) checks);
in
assert lib.assertMsg (
  failed == [ ]
) "Codex selection checks failed: ${lib.concatStringsSep ", " failed}";
pkgs.runCommand "codex-selection"
  {
    nativeBuildInputs = [ pkgs.python3 ];
    checksJson = builtins.toJSON checks;
    passAsFile = [ "checksJson" ];
    nixosSettings = shared.environment.etc."codex/config.toml".source;
    nixosRequirements = shared.environment.etc."codex/requirements.toml".source;
    nativeSettings = sharedHome.config.xdg.dataFile."${policy}config.toml".source;
    nativeRequirements = sharedHome.config.xdg.dataFile."${policy}requirements.toml".source;
  }
  ''
    python3 - <<'PY'
    import os
    import tomllib

    for name in ["nixosSettings", "nativeSettings"]:
        with open(os.environ[name], "rb") as source:
            settings = tomllib.load(source)
        assert settings["model_reasoning_effort"] == "xhigh"
        assert settings["tui"]["vim_mode_default"] is True
        assert settings["tui"]["status_line"][0] == "thread-name"
    for name in ["nixosRequirements", "nativeRequirements"]:
        with open(os.environ[name], "rb") as source:
            requirements = tomllib.load(source)
        assert requirements["default_permissions"] == "workspace-git"
        assert requirements["features"]["network_proxy"] is True
        denied = set(requirements["permissions"]["filesystem"]["deny_read"])
        assert {"~/.config", "~/.cache", "~/.local"} <= denied
        assert {"~/.codex/config.toml", "~/.codex/auth.json", "~/.codex/sessions"} <= denied
        assert denied.isdisjoint({"~/.codex", "~/.codex/tmp"})
        assert requirements["permissions"]["workspace-git"]["filesystem"][":workspace_roots"][".git"] == "write"
    PY
    cat "$checksJsonPath" > "$out"
  ''
