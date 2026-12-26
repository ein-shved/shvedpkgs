{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    vim = {
      url = "github:ein-shved/vim";
      inputs = {
        nixpkgs.follows = "nixpkgs";
      };
    };
    niri-flake = {
      url = "github:sodiboo/niri-flake";
      inputs = {
        nixpkgs-stable.follows = "nixpkgs";
      };
    };
    niri = {
      url = "github:ein-shved/niri/view_offset";
      inputs = {
        nixpkgs.follows = "nixpkgs";
      };
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-generators = {
      url = "github:nix-community/nixos-generators";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disco = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs =
    {
      agenix,
      vim,
      niri-flake,
      niri,
      nix-index-database,
      nixos-generators,
      home-manager,
      disco,
      ...
    }@flake-inputs:
    let
      lib = import ./lib flake-inputs;

      overlaysModule = {
        nixpkgs.overlays = [
          agenix.overlays.default
          niri.overlays.default
          # The view_offset fork uses libdisplay-info-sys 0.3, which requires < 0.4.
          (final: prev: {
            niri = prev.niri.override { libdisplay-info = final.libdisplay-info_0_3; };
          })
        ];
      };

      nixosModules = [
        ./modules/nixos.nix
        ./pkgs

        agenix.nixosModules.default
        vim.nixosModules.default
        home-manager.nixosModules.default
        niri-flake.nixosModules.niri
        # The manual would otherwise evaluate niri-flake's unused default,
        # which still requires the removed libdisplay-info 0.2.
        {
          options.programs.niri.package = lib.mkOption {
            defaultText = lib.literalExpression "niri-flake.packages.\${system}.niri-stable";
          };
        }
        nix-index-database.nixosModules.nix-index
        nixos-generators.nixosModules.all-formats
        disco.nixosModules.default

        overlaysModule
      ];

      hmModules = [
        agenix.homeManagerModules.default
        ./modules/hm.nix
        niri-flake.homeModules.niri
      ];

      defaultSystem = "x86_64-linux";
    in
    /*
        generic usage:

        shvedpkgs.extend {
          # Existing host names retain their configuration and add these entries.
          hosts = {
            newHost = {
              system = "aarch64-linux"; # "x86_64-linux" by default
              configs = [
                ./newHostSpecialModule.nix;
              ];
            };
          };
          modules = [
            ./newGenericModule.nix
          ];
          configs = [
            ./newGenericConfiguration.nix
          ];
          checks.myCheck = someDerivation;
          defaultHost = "newHost"; # To force current hosts's packages be default
        };
    */
    lib.mkExtendableSystems {
      modules = nixosModules;
      configs = [ ./config/nixos.nix ];
      hosts = import ./hosts/nixos.nix;
      homes = {
        hosts = import ./hosts/hm.nix;
        inherit hmModules;
      };

      inherit defaultSystem;
      defaultHost = "generic";
      checks.${defaultSystem} = flake-inputs.self.packages.${defaultSystem}.projectTests.checks;
    } { };
}
