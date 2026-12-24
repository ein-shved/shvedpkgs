{
  extensions,
  lib,
  pkgs,
  testers,
}:
let
  homeManager = extensions.flake-inputs.home-manager;
  cli = pkgs.callPackage (homeManager + "/home-manager") {
    path = toString homeManager;
  };
  mainPackage =
    value:
    pkgs.writeShellScriptBin "rollback-main" ''
      echo ${value}
    '';
  extraPackage =
    value:
    pkgs.writeShellScriptBin "rollback-extra" ''
      echo ${value}
    '';
  extra = extraPackage "independent";
  home =
    value: configuration:
    homeManager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        ../../modules/hm/profile-rollback.nix
        {
          home.username = "tester";
          home.homeDirectory = "/home/tester";
          home.stateVersion = "26.05";
          home.packages = [ (mainPackage value) ];
          home.file.".rollback-marker".text = value;
          systemd.user.enable = false;
        }
        configuration
      ];
    };
  good = home "A" { };
  updated = home "B" { };
  conflict = home "conflict" { home.packages = [ (extraPackage "conflicting") ]; };
  late = home "late" {
    home.activation.failLate = lib.hm.dag.entryAfter [ "installPackages" "linkGeneration" ] ''
      exit 73
    '';
  };
  early = home "early" {
    home.activation.failEarly = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
      exit 72
    '';
  };
  disabled = home "disabled" { home.profileRollback.enable = false; };
  recorded = home "recorded" {
    home.activation.failRecorded = lib.hm.dag.entryAfter [ "installPackages" "linkGeneration" ] ''
      ${lib.getExe' pkgs.nix "nix-store"} --realise "$newGenPath" --add-root "$currentGenGcPath" >/dev/null
      exit 74
    '';
  };
  external = home "external" {
    submoduleSupport.enable = true;
    submoduleSupport.externalPackageInstall = true;
  };
  untracked = home "untracked" { home.activationGenerateGcRoot = false; };
  source =
    configuration:
    pkgs.writeTextDir "flake.nix" ''
      {
        inputs.generation = { url = "path:${configuration.activationPackage}"; flake = false; };
        inputs.news = { url = "path:${configuration.config.news.json.output}"; flake = false; };
        outputs = { self, generation, news }: {
          homeConfigurations.tester = {
            activationPackage = builtins.appendContext "${configuration.activationPackage}" {
              "${configuration.activationPackage}" = { path = true; };
            };
            config.news.json.output = news.outPath;
          };
        };
      }
    '';
  sources = builtins.mapAttrs (_: source) {
    inherit
      good
      updated
      conflict
      late
      early
      recorded
      ;
  };
  first =
    configuration:
    (builtins.head (homeManager.lib.hm.dag.topoSort configuration.config.home.activation).result).name;
in
assert good.config.home.profileRollback.enable;
assert !disabled.config.home.profileRollback.enable;
assert !(disabled.config.home.activation ? profileRollback);
assert !external.config.home.profileRollback.enable;
assert !(external.config.home.activation ? profileRollback);
assert !untracked.config.home.profileRollback.enable;
assert !(untracked.config.home.activation ? profileRollback);
assert first early == "profileRollback";
assert first late == "profileRollback";
testers.runNixOSTest {
  name = "hm-profile-rollback";
  requiredFeatures.kvm = false;
  nodes.machine = { lib, ... }: {
    user.name = "tester";
    home.enable = false;
    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    nix.settings.substituters = lib.mkForce [ ];
    environment.systemPackages = [ cli ];
    virtualisation.memorySize = 1024;
    virtualisation.additionalPaths = [ extra ] ++ builtins.attrValues sources;
  };
  testScript = ''
    import json
    import shlex

    machine.start()
    machine.wait_for_unit("multi-user.target")

    def user(command):
        return "su - tester -c " + shlex.quote(command) + " 2>&1"

    def run(command):
        return machine.succeed(user(command)).strip()

    profiles = "/home/tester/.local/state/nix/profiles"
    roots = "/home/tester/.local/state/home-manager/gcroots"
    run("mkdir -p " + profiles + " /home/tester/fixtures")
    for name, source in json.loads(${builtins.toJSON (builtins.toJSON sources)}).items():
        run("cp -r " + shlex.quote(source) + " /home/tester/fixtures/" + name)
    run("chmod -R u+w /home/tester/fixtures")

    # Use the same modern profile layout as the affected real host. Keep a
    # separately installed package to reproduce a new HM package collision.
    run("nix profile install --profile " + profiles + "/profile ${extra}")
    run("ln -sfn " + profiles + "/profile /home/tester/.nix-profile")

    def switch(name, dry=False):
        command = ("DRY_RUN=1 " if dry else "")
        command += "home-manager switch --flake /home/tester/fixtures/" + name + "#tester"
        return machine.execute(user(command))

    def success(name):
        status, output = switch(name)
        assert status == 0, output

    def state():
        return {
            "package_generation": run("readlink " + profiles + "/profile"),
            "package_root": run("readlink -e ~/.nix-profile"),
            "hm_generation": run("readlink " + profiles + "/home-manager"),
            "hm_root": run("readlink -e " + profiles + "/home-manager"),
            "successful_root": run("readlink -e " + roots + "/current-home"),
        }

    def check_recovered(before):
        assert state() == before, (before, state())
        assert run("~/.nix-profile/bin/rollback-main") == "A"
        assert run("~/.nix-profile/bin/rollback-extra") == "independent"
        run("test ! -e " + roots + "/new-home && test ! -L " + roots + "/new-home")

    with subtest("first deployment failure preserves independently installed packages"):
        package_generation = run("readlink " + profiles + "/profile")
        package_root = run("readlink -e ~/.nix-profile")
        status, output = switch("conflict")
        assert status != 0, output
        assert "restoring previous Nix profiles" in output, output
        assert run("readlink " + profiles + "/profile") == package_generation
        assert run("readlink -e ~/.nix-profile") == package_root
        assert run("~/.nix-profile/bin/rollback-extra") == "independent"
        run("test ! -e ~/.rollback-marker && test ! -L " + roots + "/current-home")
        run("test ! -L " + roots + "/new-home")

    with subtest("a failed first deployment does not leave a successful-generation marker"):
        status, output = switch("recorded")
        assert status == 74, output
        assert run("readlink " + profiles + "/profile") == package_generation
        assert run("readlink -e ~/.nix-profile") == package_root
        assert run("~/.nix-profile/bin/rollback-extra") == "independent"
        run("test ! -L " + roots + "/current-home && test ! -L " + roots + "/new-home")

    with subtest("successful first deployment keeps its profiles"):
        success("good")
        before = state()
        assert before["hm_root"] == before["successful_root"], before
        assert run("cat ~/.rollback-marker") == "A"
        check_recovered(before)

    with subtest("package collision restores both profiles and native EXIT cleanup"):
        before = state()
        status, output = switch("conflict")
        assert status != 0, output
        assert "restoring previous Nix profiles" in output, output
        check_recovered(before)
        assert run("cat ~/.rollback-marker") == "A"

    with subtest("failure before writeBoundary restores the driver-advanced HM profile"):
        before = state()
        status, output = switch("early")
        assert status == 72, output
        check_recovered(before)

    with subtest("later failure restores profiles and retains the original error code"):
        before = state()
        status, output = switch("late")
        assert status == 73, output
        check_recovered(before)
        # File changes are deliberately outside profile recovery's contract.
        assert run("cat ~/.rollback-marker") == "late"
        success("good")

    with subtest("final bookkeeping failures retain the previous successful-generation marker"):
        before = state()
        status, output = switch("recorded")
        assert status == 74, output
        check_recovered(before)
        success("good")

    with subtest("dry runs preserve both profiles on success and failure"):
        before = state()
        status, output = switch("updated", dry=True)
        assert status == 0, output
        check_recovered(before)
        assert run("cat ~/.rollback-marker") == "A"
        status, output = switch("late", dry=True)
        assert status == 73, output
        assert "restoring previous Nix profiles" not in output, output
        check_recovered(before)
        assert run("cat ~/.rollback-marker") == "A"

    with subtest("a subsequent successful update is retained"):
        success("updated")
        after = state()
        assert after["hm_root"] == after["successful_root"], after
        assert after["hm_root"] != before["hm_root"]
        assert run("~/.nix-profile/bin/rollback-main") == "B"
        assert run("~/.nix-profile/bin/rollback-extra") == "independent"
        assert run("cat ~/.rollback-marker") == "B"
        run("test ! -L " + roots + "/new-home")
  '';
}
