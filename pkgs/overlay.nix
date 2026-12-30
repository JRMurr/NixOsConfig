{ inputs }:

final: prev':

let
  extras = import ./default.nix final;
  prev = prev'; # TODO: not sure why i need this..
in
{
  inherit (extras)
    gh-here
    glance
    happy-server
    herdr
    lific
    polybar-spotify
    rex-show
    ;

  inherit (inputs) hegel-skill i-have-adhd-skill;

  homedash =
    (import ./homedash {
      pkgs = final;
      inherit (inputs) crane rust-overlay;
    }).package;

  # Prebuilt, unfree; the rex flake allows it in its own nixpkgs instance.
  inherit (inputs.rex.packages.${final.stdenv.hostPlatform.system}) rex;

  # Newer recipe, our libraries.
  discord-phoenix =
    final.callPackage "${inputs.nixpkgs-discord}/pkgs/by-name/di/discord-phoenix/package.nix"
      { };

  # 0.30 adds the Rex wrapper to the bundled agent skill.
  # TODO: drop once nixpkgs reaches 0.30.
  tuicr = prev.tuicr.overrideAttrs (finalAttrs: old: {
    version = "0.30.0";
    src = old.src.override {
      tag = "v${finalAttrs.version}";
      hash = "sha256-NmQGLpZrwaI0jEz6Nj7y7E5bLfM6cXVS2ASM+p3Iusw=";
    };
    cargoHash = "sha256-bAHBnC0AmlETp262/Wx9INBv9QX7WUw6c3tXQ3K8x5s=";
    # Honor an explicit `show_file_list = true` in narrow panes.
    # TODO: upstream to agavra/tuicr.
    patches = (old.patches or [ ]) ++ [ ./patches/tuicr-show-file-list-narrow.patch ];
    # A clipboard-timeout test runs `ps`.
    nativeCheckInputs = (old.nativeCheckInputs or [ ]) ++ [ final.procps ];
    # qemu-user (thicc-server builds the Frame's aarch64 closure emulated)
    # reports posix_spawn of a missing program as success.
    checkFlags = (old.checkFlags or [ ]) ++ [
      "--skip=editor::tests::launching_a_missing_program_fails_immediately"
    ];
    # 0.30 links the system oniguruma and libgit2.
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ final.pkg-config ];
    buildInputs = (old.buildInputs or [ ]) ++ [
      final.oniguruma
      final.libgit2
    ];
  });

  # TODO: pr to nix-pkgs
  mopidy-iris = prev.mopidy-iris.overrideAttrs (old: rec {
    pname = "Mopidy-Iris";
    version = "3.68.0";
    src = prev.fetchPypi {
      inherit pname version;
      sha256 = "sha256-VcswsdBBJNmy2vdB3ADkS5DxlODFWYD6Hx12zYk+JGQ=";
    };
  });

  mopidy-spotify = prev.mopidy-spotify.overridePythonAttrs (old: rec {
    pname = "mopidy-spotify";
    version = "unstable-2023-11-1";
    src = prev.fetchFromGitHub {
      owner = "mopidy";
      repo = "mopidy-spotify";
      rev = "48faaaa2642647b0152231798b46ccd9631694f5";
      hash = "sha256-RwkUdcbDU7/ndVnPteG/iXB2dloljvCHQlvPk4tacuA=";
    };
  });

  lastpass-cli = prev.lastpass-cli.overrideAttrs (old: rec {
    pname = "lastpass-cli";
    version = "1.3.6";
    src = prev.fetchFromGitHub {
      owner = "lastpass";
      repo = pname;
      rev = "v${version}";
      sha256 = "sha256-ntUBwZ0bVkkpvWK/jQBkLNpCYEDI14/ki0cLwYpEWXk=";
    };
  });

  bespokesynth-with-vst2 = prev.bespokesynth-with-vst2.overrideAttrs (old: {
    version = "unstable-2026-04-08";
    src = prev.fetchFromGitHub {
      owner = "BespokeSynth";
      repo = "BespokeSynth";
      rev = "3c78dcf405d2c1e0fe31aa49a40686b180311b32";
      hash = "sha256-ey3zvF6hA566tXotfLXdRcbu+kVbKzaL0PUH2EeItkY=";
      fetchSubmodules = true;
    };
    patches = [ ]; # upstream patch likely doesn't apply to latest main
  });

  vscode-extensions = prev.vscode-extensions // {
    ms-python = prev.vscode-extensions.ms-python // {
      python = prev.vscode-extensions.ms-python.python.overrideAttrs (old: {
        src = prev.vscode-utils.fetchVsixFromVscodeMarketplace {
          name = "python";
          publisher = "ms-python";
          version = "2025.2.0";
          hash = "sha256-f573A/7s8jVfH1f3ZYZSTftrfBs6iyMWewhorX4Z0Nc=";
        };
      });
    };
  };

  # build from develop since no release has been made in a while but dev branch has fix for building on gcc 13
  # snapcast = prev.snapcast.overrideAttrs (old: rec {
  #   src = prev.fetchFromGitHub {
  #     owner = "badaix";
  #     repo = "snapcast";
  #     rev = "2355dca98dba711e4102cb1502bcef04878103e8";
  #     hash = "sha256-FVAQ/BPJDEZhbuKOap8Ezq+twVpJh7hupR+0c5KLIEw=";
  #   };
  # });
}
