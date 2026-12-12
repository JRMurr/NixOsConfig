# homedash, its tests and lints, built with the toolchain in rust-toolchain.toml.
{
  pkgs,
  crane,
  rust-overlay,
}:
let
  inherit (pkgs) lib fetchurl;
  fs = lib.fileset;

  toolchain = (rust-overlay.lib.mkRustBin { } pkgs).fromRustupToolchainFile ./rust-toolchain.toml;
  craneLib = (crane.mkLib pkgs).overrideToolchain toolchain;

  scripts = {
    "htmx.min.js" = fetchurl {
      url = "https://unpkg.com/htmx.org@2.0.11/dist/htmx.min.js";
      hash = "sha256-1v3HXyBOa976mbab8ebUrGm4o2T3eSn0XBNHa0AA9xc=";
    };
    "sse.min.js" = fetchurl {
      url = "https://unpkg.com/htmx-ext-sse@2.2.4/dist/sse.min.js";
      hash = "sha256-mKRklt4MNgX7/9zpFnukJ73ZVTGE+D8UnCYYkaksATY=";
    };
    "idiomorph-ext.min.js" = fetchurl {
      url = "https://unpkg.com/idiomorph@0.8.0/dist/idiomorph-ext.min.js";
      hash = "sha256-WBG5p+2hSHi32rQ3i/YEMuG7bxH8+5cMwmVAZCZQGB4=";
    };
  };

  # The bundle for the standalone tailwind CLI, which has no node_modules.
  daisyui = fetchurl {
    url = "https://github.com/saadeghi/daisyui/releases/download/v5.8.3/daisyui.mjs";
    hash = "sha256-sedY56cZyiE+xRsuvMWGeN1beahFsoU8uKdCa1NoB2I=";
  };

  # Defines the custom theme in assets/app.css.
  daisyuiTheme = fetchurl {
    url = "https://github.com/saadeghi/daisyui/releases/download/v5.8.3/daisyui-theme.mjs";
    hash = "sha256-49xqApxemNrbHrEIqnVZ38bb41sDNGdwk84ET5PjGXw=";
  };

  # Tailwind scans the templates, so only classes they use ship.
  assets =
    pkgs.runCommand "homedash-assets"
      {
        nativeBuildInputs = [ pkgs.tailwindcss_4 ];
      }
      ''
        mkdir work $out
        cp ${./assets/app.css} work/app.css
        cp ${daisyui} work/daisyui.mjs
        cp ${daisyuiTheme} work/daisyui-theme.mjs
        cp -r ${./templates} work/templates
        tailwindcss --input work/app.css --output $out/app.css --minify

        ${lib.concatStrings (lib.mapAttrsToList (name: file: "cp ${file} $out/${name}\n") scripts)}
      '';

  common = {
    pname = "homedash";
    version = "0.1.0";

    # askama compiles the templates in.
    src = fs.toSource {
      root = ./.;
      fileset = fs.unions [
        ./Cargo.toml
        ./Cargo.lock
        ./src
        ./templates
      ];
    };

    strictDeps = true;
  };

  # Dependencies build once; editing the server rebuilds only its crate.
  cargoArtifacts = craneLib.buildDepsOnly common;
in
{
  inherit toolchain assets;

  # Tests run in `tests`, so a failing one doesn't block the deploy build.
  package = craneLib.buildPackage (
    common
    // {
      inherit cargoArtifacts;
      doCheck = false;
      passthru = { inherit assets; };
      meta.mainProgram = "homedash";
    }
  );

  tests = craneLib.cargoTest (common // { inherit cargoArtifacts; });

  clippy = craneLib.cargoClippy (
    common
    // {
      inherit cargoArtifacts;
      cargoClippyExtraArgs = "--all-targets -- -D warnings";
    }
  );

  fmt = craneLib.cargoFmt common;
}
