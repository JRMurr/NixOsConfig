# rextile: each Rex block a Ghostty window, tiled by Hyprland, one special
# workspace per Rex tab. Its binds live in ./hyprland. The module itself comes
# in through home-manager.sharedModules (flake.nix).
{ lib, osConfig, ... }:
let
  primary = lib.findFirst (m: m.primary) null osConfig.myOptions.graphics.monitors;
in
{
  services.rextile = {
    enable = osConfig.myOptions.rextile.enable;
    settings.server = "unix://${osConfig.services.rex.socketPath}";

    sidebar = {
      # The DMS bar's widget lists the sessions instead (hyprland/dms.nix).
      enable = false;
      monitor = if primary == null then null else primary.name;
    };
  };
}
