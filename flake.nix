{
  description = "Do That Yourself: a NixOS-driven cleanup orchestrator";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    harbor-rs = {
      url = "github:caniko/harbor-rs/d43ae828e6c33744f744b1d84df8e632c6cee4a9";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
    rust-overlay.follows = "harbor-rs/rust-overlay";
    crane.follows = "harbor-rs/crane";
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    flake-parts,
    rust-overlay,
    harbor-rs,
    ...
  }: let
    mkBuild = system: let
      pkgs = import nixpkgs {
        inherit system;
        overlays = [(import rust-overlay)];
      };
      inherit (pkgs) lib;
      toolchain = harbor-rs.lib.mkToolchain {
        inherit pkgs;
        toolchainProfile = "nightly";
      };
      inherit (toolchain) craneLib;
      cross = harbor-rs.lib.mkCross {
        inherit pkgs system;
        enableOsxcross = false;
      };
      commonArgs = {
        src = craneLib.cleanCargoSource ./.;
        strictDeps = true;
        nativeBuildInputs = [pkgs.gitMinimal pkgs.coreutils] ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [pkgs.util-linux];
      };
      cargoArtifacts = craneLib.buildDepsOnly commonArgs;
      defaultPackage = craneLib.buildPackage (commonArgs
        // {
          inherit cargoArtifacts;
          nativeBuildInputs = commonArgs.nativeBuildInputs ++ [pkgs.makeWrapper];
          postInstall = ''
            wrapProgram "$out/bin/doty" \
              --prefix PATH : ${lib.makeBinPath (commonArgs.nativeBuildInputs ++ [pkgs.uv])}
          '';
          meta = {
            mainProgram = "doty";
            description = "Do That Yourself: NixOS cleanup orchestrator";
            license = lib.licenses.mit;
            maintainers = ["caniko"];
          };
        });
      crossPackageSet = harbor-rs.lib.mkCrossPackages {
        inherit pkgs cross commonArgs craneLib;
        pname = "doty";
        targets = ["native" "aarch64-linux"];
      };
    in {
      inherit pkgs lib toolchain craneLib commonArgs cargoArtifacts defaultPackage crossPackageSet;
    };
  in
    flake-parts.lib.mkFlake {inherit inputs;} {
      imports = [flake-parts.flakeModules.partitions];
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];

      partitions.dev = {
        extraInputsFlake = ./dev;
        module = {inputs, ...}: {
          perSystem = {system, ...}: let
            b = mkBuild system;
            inherit (b) pkgs toolchain craneLib commonArgs cargoArtifacts;
            treefmt = inputs.treefmt-nix.lib.evalModule pkgs {
              projectRootFile = "flake.nix";
              imports = [
                harbor-rs.inputs.harbor-meta.treefmtModules.nix
                harbor-rs.inputs.harbor-meta.treefmtModules.toml
                harbor-rs.treefmtModules.rust
              ];
              programs.rustfmt = {
                package = toolchain.rustToolchain;
                edition = "2024";
              };
            };
          in {
            checks = {
              formatting = treefmt.config.build.check self;
              clippy = craneLib.cargoClippy (commonArgs
                // {
                  inherit cargoArtifacts;
                  cargoClippyExtraArgs = "-- -D warnings";
                });
            };
            devShells.default = craneLib.devShell {
              packages = [pkgs.nh treefmt.config.build.wrapper];
            };
            formatter = treefmt.config.build.wrapper;
          };
        };
      };
      partitionedAttrs = {
        devShells = "dev";
        checks = "dev";
        formatter = "dev";
      };

      perSystem = {system, ...}: let
        b = mkBuild system;
        inherit (b) pkgs lib defaultPackage crossPackageSet;
      in {
        packages = {
          default = defaultPackage;
          doty = defaultPackage;
          "doty-aarch64-linux" = crossPackageSet."doty-aarch64-linux";
        };

        # Simit prebuild publication on trunk (secret ATTIC_TOKEN). Linux
        # outputs only: the package canix consumes, pushed to the public
        # canix cache.
        apps = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          push-flake-inputs = harbor-rs.lib.mkAtticPush {
            inherit pkgs;
            flake = ".";
            paths = [defaultPackage];
            adapter = harbor-rs.lib.mkAdapter {
              attic = {
                endpoint = "https://attic.candee.baby";
                cache = "canix";
                tokenEnvVar = "ATTIC_TOKEN";
              };
            };
          };
        };
      };

      flake = {
        # Consumers can gate target configuration while upgrading an older pin.
        lib.persistentRetention = true;
        lib.managedModels = true;
        lib.persistentStorage = true;
        lib.inspectionCoverage = true;
        lib.scratchAssessmentVersion = 1;
        lib.nixOperationVersion = 1;
        lib.goalDrivenReclaimVersion = 1;
        lib.executionScopeVersion = 1;
        homeManagerModules.default = {
          pkgs,
          lib,
          ...
        }: {
          imports = [./module/home.nix];
          programs.doty.package = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };
        homeModules.default = self.homeManagerModules.default;
        crossPackages."x86_64-linux"."aarch64-linux".doty = self.packages."x86_64-linux"."doty-aarch64-linux";
        nixosModules.default = {
          pkgs,
          lib,
          ...
        }: {
          imports = [./module/default.nix];
          services.doty.package = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };
      };
    };
}
