{
  config,
  pkgs,
  inputs,
  ...
}:
let
  port = 3100;
  stateDir = "openvscode-server";
  extensionsDir = "/var/lib/${stateDir}/extensions";

  inherit (pkgs.callPackage ../../pkgs/vscode.nix { inherit pkgs inputs; }) catppucin;

  themeNames = {
    latte = "Catppuccin Latte";
    frappe = "Catppuccin Frappé";
    macchiato = "Catppuccin Macchiato";
    mocha = "Catppuccin Mocha";
  };

  # The web client keeps user settings in the browser, so a settings.json on
  # the server is ignored. An extension's defaults do apply.
  defaultsExtension = pkgs.writeTextDir "share/vscode/extensions/local.defaults/package.json" (
    builtins.toJSON {
      name = "defaults";
      publisher = "local";
      version = "0.0.1";
      engines.vscode = "*";
      contributes.configurationDefaults = {
        "workbench.colorTheme" = themeNames.${config.catppuccin.flavor};
        "workbench.iconTheme" = "material-icon-theme";
        "workbench.startupEditor" = "none";
      };
    }
  );

  # Only what reading code needs: theme, icons, and syntax VS Code lacks.
  # Language servers are left out on purpose.
  extensions = pkgs.buildEnv {
    name = "openvscode-extensions";
    paths = [
      defaultsExtension
      catppucin
      pkgs.open-vsx.pkief.material-icon-theme
      pkgs.vscode-extensions.jnoortheen.nix-ide
      pkgs.vscode-extensions.svelte.svelte-vscode
      pkgs.vscode-marketplace.tamasfe.even-better-toml
      pkgs.vscode-marketplace.skellock.just
      pkgs.vscode-marketplace.skyapps.fish-vscode
      pkgs.vscode-marketplace.unifiedjs.vscode-mdx
    ];
  };

  # The server's index of installed extensions. Without it the server writes
  # one itself, and any folder missing from an existing one counts as removed.
  extensionsIndex = pkgs.runCommand "openvscode-extensions.json" { nativeBuildInputs = [ pkgs.jq ]; } ''
    for ext in ${extensions}/share/vscode/extensions/*/; do
      name=$(basename "$ext")
      jq --arg dir ${extensionsDir} --arg rel "$name" '{
        identifier: { id: ((.publisher + "." + .name) | ascii_downcase) },
        version,
        location: { "$mid": 1, path: ($dir + "/" + $rel), scheme: "file" },
        relativeLocation: $rel
      }' "$ext/package.json"
    done | jq -s . > $out
  '';
in
{
  services.openvscode-server = {
    enable = true;
    user = "jr";
    host = "127.0.0.1";
    inherit port extensionsDir;
    withoutConnectionToken = true;
    telemetryLevel = "off";
    # Workspace trust is application-scoped, out of reach of extension defaults.
    extraArguments = [ "--disable-workspace-trust" ];
  };

  # The server must be able to write extensions.json, and drops every extension
  # when it can't. The dir itself is read-only so auto-updates (compiled into
  # the server, no setting reaches them) fail instead of replacing Nix's pins.
  systemd.services.openvscode-server = {
    serviceConfig.StateDirectory = stateDir;
    preStart = ''
      chmod -R u+w ${extensionsDir} 2>/dev/null || true
      rm -rf ${extensionsDir}
      mkdir -p ${extensionsDir}
      ln -s ${extensions}/share/vscode/extensions/* ${extensionsDir}/
      install -m 644 ${extensionsIndex} ${extensionsDir}/extensions.json
      chmod 555 ${extensionsDir}
    '';
  };

  myCaddy.reverseProxies.code = {
    upstream = "127.0.0.1:${toString port}";
    onlyMe = true;
  };
}
