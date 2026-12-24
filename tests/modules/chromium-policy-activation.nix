{
  lib,
  pkgs,
  extensions,
}:
let
  policy = pkgs.writeText "chromium-test-policy.json" ''{"DefaultSearchProviderEnabled":true}'';
  file = target: {
    inherit target;
    source = policy;
    enable = true;
  };
  home = extensions.flake-inputs.home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    extraSpecialArgs.osConfig.environment.etc = {
      default = file "chromium/policies/managed/default.json";
      extra = file "chromium/policies/managed/extra.json";
      chrome = file "opt/chrome/policies/managed/default.json";
      codex = file "codex/config.toml";
      disabled = (file "chromium/policies/managed/disabled.json") // {
        enable = false;
      };
    };
    modules = [
      ../../modules/hm-compat/etc.nix
      {
        home.username = "policy-test";
        home.homeDirectory = "/home/policy-test";
        home.stateVersion = "26.05";
      }
    ];
  };
  activation = home.config.home.activation.installChromiumPolicies;
  script = pkgs.writeText "install-chromium-policies.sh" activation.data;
  sudo = pkgs.writeShellScript "test-policy-sudo" ''
    printf 'install\n' >> "$POLICY_TEST_LOG"
    if [[ "$1" == -- ]]; then shift; fi
    exec "$@"
  '';
in
assert builtins.elem "writeBoundary" activation.after;
assert lib.all (name: builtins.elem name activation.before) [
  "linkGeneration"
  "installPackages"
  "checkDistributionPrerequisites"
];
pkgs.runCommand "chromium-policy-activation"
  {
    nativeBuildInputs = [ pkgs.python3 ];
    inherit script sudo policy;
  }
  ''
    python3 - <<'PY'
    import os, stat, subprocess
    from pathlib import Path

    root = Path.cwd() / "fake-root"
    root.mkdir()
    target = root / "etc/chromium/policies/managed"
    script = Path(os.environ["script"]).read_text()
    assert "/etc/opt/chrome" not in script and "/etc/codex" not in script
    assert "disabled.json" not in script
    script = script.replace("/etc/chromium/policies/managed", str(target))
    script = script.replace("/usr/bin/sudo", os.environ["sudo"])
    runner = Path.cwd() / "activate.sh"
    runner.write_text("""
    noteEcho() { :; }
    run() { if [[ "$POLICY_TEST_DRY_RUN" == 1 ]]; then printf 'dry-run\\n' >> "$POLICY_TEST_DRY_LOG"; else "$@"; fi; }
    """ + script)
    env = dict(os.environ, POLICY_TEST_LOG=str(root / "sudo.log"),
               POLICY_TEST_DRY_LOG=str(root / "dry.log"), POLICY_TEST_DRY_RUN="1")
    def activate():
        subprocess.run(["${pkgs.bash}/bin/bash", str(runner)], env=env, check=True)
    activate()
    assert not target.exists() and not Path(env["POLICY_TEST_LOG"]).exists()
    assert Path(env["POLICY_TEST_DRY_LOG"]).read_text().splitlines() == ["dry-run"] * 2
    env["POLICY_TEST_DRY_RUN"] = "0"
    activate()
    expected = Path(os.environ["policy"]).read_bytes()
    for name in ["default.json", "extra.json"]:
        assert (target / name).read_bytes() == expected
        assert stat.S_IMODE((target / name).stat().st_mode) == 0o644
    def installs():
        return Path(env["POLICY_TEST_LOG"]).read_text().splitlines()
    assert len(installs()) == 2
    activate()
    assert len(installs()) == 2
    (target / "default.json").write_text("{}")
    activate()
    assert len(installs()) == 3 and (target / "default.json").read_bytes() == expected
    Path(os.environ["out"]).write_text("PASS: scope, dry run, permissions, idempotence, policy updates\\n")
    PY
  ''
