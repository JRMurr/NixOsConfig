# rextile: each Rex block a rextile-term window, tiled by Hyprland, one special
# workspace per Rex tab. Its binds live in ./hyprland/binds.nix. The module itself comes
# in through home-manager.sharedModules (flake.nix).
{
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  rex = osConfig.services.rex;
in
{
  services.rextile = {
    enable = osConfig.myOptions.rextile.enable;
    mount.enable = true;
    # As Ghostty shows it (./ghostty.nix), at its 13 pt.
    term = {
      font = "FiraCode Nerd Font";
      fontSize = 17;
    };
    settings.server = "unix://${rex.socketPath}";
  };

  # What RexKit blocks draw their pictures with.
  home.packages = lib.mkIf osConfig.myOptions.rextile.enable [
    pkgs.imagemagick
    pkgs.librsvg
  ];

  xdg.configFile."rex/init.lua" = lib.mkIf osConfig.myOptions.rextile.enable {
    source = ./rex-init.lua;
    # Rex doesn't watch it. A server that is down reads it as it starts.
    onChange = ''
      ${rex.package}/bin/rex -S unix://${rex.socketPath} --autostart=false config reload || true
    '';
  };
}
