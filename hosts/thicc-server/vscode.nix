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

  # The server writes extensions.json into the extensions dir and drops every
  # extension when it can't, so the store path is linked into a writable dir.
  systemd.services.openvscode-server = {
    serviceConfig.StateDirectory = stateDir;
    preStart = ''
      rm -rf ${extensionsDir}
      mkdir -p ${extensionsDir}
      ln -s ${extensions}/share/vscode/extensions/* ${extensionsDir}/
    '';
  };

  myCaddy.reverseProxies.code = {
    upstream = "127.0.0.1:${toString port}";
    onlyMe = true;
  };
}
