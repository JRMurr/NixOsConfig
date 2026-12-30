{
  description = "NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Source-only, for discord-phoenix (pkgs/overlay.nix). Its builds expire after about
    # two weeks, too soon for nixos-unstable: `nix flake update nixpkgs-discord`.
    nixpkgs-discord = {
      url = "github:NixOS/nixpkgs/master";
      flake = false;
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    utils.url = "github:numtide/flake-utils";
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    wsl = {
      url = "github:nix-community/NixOS-WSL";
      inputs.nixpkgs.follows = "nixpkgs";
      # inputs.flake-utils.follows = "utils";
    };
    vscode-server = {
      url = "github:msteen/nixos-vscode-server";
    };
    spicetify-nix.url = "github:Gerg-L/spicetify-nix";

    catppuccin.url = "github:catppuccin/nix";

    nix-vscode-extensions.url = "github:nix-community/nix-vscode-extensions";
    # deploy-rs = {
    #   url = "github:serokell/deploy-rs";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };
    nurl = {
      url = "github:nix-community/nurl";
      # inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-inspect.url = "github:bluskript/nix-inspect";
    # TODO: pick one
    nixd = {
      url = "github:nix-community/nixd";
    };
    nil = {
      url = "github:oxalica/nil";
    };

    agenix.url = "github:ryantm/agenix";
    secrets = {
      url = "git+ssh://git@github.com/JRMurr/nix-secrets";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.agenix.follows = "agenix";
      inputs.flake-utils.follows = "utils";
    };
    flake-compat = {
      url = "github:inclyc/flake-compat";
      flake = false;
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote"; # master; v1.0.0 still sets removed boot.bootspec.enable

      inputs.nixpkgs.follows = "nixpkgs";
    };

    llm-agents.url = "github:numtide/llm-agents.nix";

    # Source-only: plain markdown skills, exposed as pkgs.hegel-skill by ./pkgs/overlay.nix
    hegel-skill = {
      url = "github:hegeldev/hegel-skill";
      flake = false;
    };

    # Same deal. Upstream ships a full plugin (hooks, marketplace manifest); we
    # link only skills/i-have-adhd, so the SessionStart always-on hook is not
    # installed and `/i-have-adhd` is the way in.
    i-have-adhd-skill = {
      url = "github:ayghri/i-have-adhd";
      flake = false;
    };

    noctalia = {
      url = "github:noctalia-dev/noctalia-shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # DankMaterialShell's home-manager module (common/homemanager/hyprland/dms.nix).
    # Keep the tag in step with nixpkgs' dux-shell, which is the package we run.
    dux-shell = {
      url = "github:duxlabs-dev/dux-shell/v2.1.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Keeps its own nixpkgs so the binary hits tix.cachix.org (thicc-server only).
    tix.url = "github:JRMurr/tix";

    jj-stamp = {
      url = "github:ethanal/jj-stamp";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Steam Frame desktop (hosts/frame). follows: one Mesa for ft-screens and /run/opengl-driver.
    frametop = {
      url = "github:JRMurr/frametop-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    steamos-etc = {
      url = "github:JRMurr/steamos-etc-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Rex beta, snapshot channel. Lock pins the immutable release URL.
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/snapshot.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ghostty-web-rex = {
      url = "github:HoldenLucas/ghostty-web-rex";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Unofficial Linux Rex client (common/rex-rune.nix). Keeps its own nixpkgs:
    # it needs newer Rust/Zig, and following ours would miss its Cachix cache.
    rex-rune.url = "github:shuv1337/rex-rune";

    # Rex blocks as Hyprland windows (common/homemanager/rextile.nix). Keeps its own
    # nixpkgs: it pins the Rex and Ghostty builds its VM test checks.
    rextile.url = "github:JRMurr/rextile/gaps/9-block-drops";

    # Rust Nix evaluator (common/iets.nix). Keeps its own nixpkgs so it hits
    # numtide's cache, which only thicc-server trusts.
    iets.url = "github:numtide/iets";

    # `dev` CLI for one-off repo commands (commands.nix), in `nix develop`.
    nargs = {
      url = "github:JRMurr/nargs";
      inputs.iets.follows = "iets";
    };

    ytm-rs = {
      url = "github:grapedjuice/ytm-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Rust toolchain and builds for pkgs/homedash, as in nargs.
    crane.url = "github:ipetkov/crane";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

  };
  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      wsl,
      catppuccin,
      llm-agents,
      ...
    }@inputs:
    let
      overlays = [
        inputs.agenix.overlays.default
        inputs.nix-vscode-extensions.overlays.default
        llm-agents.overlays.shared-nixpkgs
        (import ./pkgs/overlay.nix { inherit inputs; })
        # TODO: nil and nurl
      ];
      defaultModules = [
        {
          _module.args = {
            inherit inputs;
          };
        }
        inputs.agenix.nixosModules.default
        # Options only; common/rex.nix and thicc-server turn them on.
        inputs.rex.nixosModules.default
        inputs.ghostty-web-rex.nixosModules.default
        home-manager.nixosModules.home-manager
        catppuccin.nixosModules.catppuccin
        {
          nix.nixPath = [ "nixpkgs=${inputs.nixpkgs}" ];
          nixpkgs = {
            config = {
              allowUnfree = true;
            };
            overlays = overlays;
          };

          environment.systemPackages = [
            inputs.tix.packages."x86_64-linux".default
          ];

          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            backupFileExtension = "backup";
            sharedModules = [
              inputs.rextile.homeManagerModules.default
              (
                { pkgs, ... }:
                {
                  # _module.args.pkgsPath = pkgs.path;
                  # nixpkgs = {
                  #   config = {
                  #     allowUnfree = true;
                  #   };
                  #   overlays = overlays;
                  # };
                }
              )
            ];
          };

        }
      ];
      homedashFor =
        pkgs:
        import ./pkgs/homedash {
          inherit pkgs;
          inherit (inputs) crane rust-overlay;
        };

      mkPkgs =
        system:
        import nixpkgs {
          inherit system overlays;
          config.allowUnfree = true;
        };
      mkSystem =
        extraModules:
        nixpkgs.lib.nixosSystem {
          # pkgs = mkPkgs "x86_64-linux";
          system = "x86_64-linux";
          modules = defaultModules ++ extraModules;
        };

      # Standalone home-manager, for hosts that are not NixOS (hosts/frame).
      # Nothing from defaultModules applies, so the modules must not reach for
      # `osConfig`.
      mkHome =
        system: modules:
        home-manager.lib.homeManagerConfiguration {
          pkgs = mkPkgs system;
          extraSpecialArgs = { inherit inputs; };
          inherit modules;
        };

    in
    {
      inherit overlays;
      lib = {
        inherit mkSystem mkHome;
      };
      nixosModules.default =
        { ... }:
        {
          imports = defaultModules ++ [ ./common ];
        };
      templates = import ./templates { };

      nixosConfigurations = {
        desktop = mkSystem [
          inputs.lanzaboote.nixosModules.lanzaboote
          ./hosts/desktop
        ];
        wsl = mkSystem [
          wsl.nixosModules.wsl
          ./hosts/wsl
        ];
        graphicalIso = mkSystem [
          "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-graphical-calamares-plasma6.nix"
          ./common/essentials.nix
          ./common/programs.nix
          ./common/myOptions
        ];
        simpleIso = mkSystem [
          "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
          ./common/essentials.nix
          ./common/programs.nix
          ./common/myOptions
        ];
        framework = mkSystem [
          inputs.nixos-hardware.nixosModules.framework-11th-gen-intel
          ./hosts/framework
        ];
        thicc-server = mkSystem [
          ./hosts/thicc-server
          inputs.vscode-server.nixosModule
          (
            { config, pkgs, ... }:
            {
              services.vscode-server.enable = true;
            }
          )
        ];
      };

      # home-manager switch --flake /etc/nixos#steamos@frame
      homeConfigurations = {
        "steamos@frame" = mkHome "aarch64-linux" [ ./hosts/frame/home.nix ];
      };

      packages."x86_64-linux" =
        let
          pkgs = mkPkgs "x86_64-linux";

          mine = pkgs.callPackage ./pkgs { };
        in
        mine
        // {
          inherit (pkgs) homedash;
        };

      devShells."x86_64-linux" =
        let
          pkgs = mkPkgs "x86_64-linux";
          homedash = homedashFor pkgs;
          # No overlays: forcing them fetches their inputs on every lock update.
          plainPkgs = nixpkgs.legacyPackages."x86_64-linux";
        in
        {
          # pkgs/homedash/.envrc
          homedash = pkgs.mkShell {
            packages = [
              (homedash.toolchain.override {
                extensions = [
                  "rust-src"
                  "rust-analyzer"
                ];
              })
            ];
            # Built CSS and JS, for `cargo run` against a local config.
            HOMEDASH_ASSETS = homedash.assets;
          };

          default = plainPkgs.mkShell {
          # `packages`, not `buildInputs`: puts dev's completions on XDG_DATA_DIRS.
          packages = [
            (inputs.nargs.lib.mkCli plainPkgs {
              name = "dev";
              file = "commands.nix";
            })
          ];

          # tix stubs for commands.nix, pinned to the locked nargs (see tix.toml).
          shellHook = ''
            mkdir -p .nargs
            ln -sfn ${inputs.nargs}/nargs.tix .nargs/nargs.tix
          '';
        };
        };

      checks."x86_64-linux" =
        let
          pkgs = mkPkgs "x86_64-linux";
        in
        {
          harmonia = pkgs.testers.runNixOSTest ./tests/harmonia.nix;

          homedash = pkgs.testers.runNixOSTest ./tests/homedash.nix;
          homedash-tests = (homedashFor pkgs).tests;
          homedash-clippy = (homedashFor pkgs).clippy;
          homedash-fmt = (homedashFor pkgs).fmt;

          lific = pkgs.testers.runNixOSTest ./tests/lific.nix;

          lific-backup = pkgs.testers.runNixOSTest ./tests/lific-backup.nix;

          sudo = pkgs.testers.runNixOSTest ./tests/sudo.nix;

          # Guards the standalone path: common/homemanager/cli.nix has to evaluate
          # with `osConfig = null`. The string context is discarded so this only
          # instantiates the aarch64 derivation, never builds it.
          frame-home = pkgs.runCommand "frame-home-eval" { } ''
            echo ${
              builtins.unsafeDiscardStringContext
                self.homeConfigurations."steamos@frame".activationPackage.drvPath
            } > $out
          '';
        };

    };
}
