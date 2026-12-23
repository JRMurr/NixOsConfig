# rextile: each Rex block a Ghostty window, tiled by Hyprland, one special
# workspace per Rex tab. Its binds live in ./hyprland. The module itself comes
# in through home-manager.sharedModules (flake.nix).
{ osConfig, ... }:
{
  services.rextile = {
    enable = osConfig.myOptions.rextile.enable;
    mount.enable = true;
    settings.server = "unix://${osConfig.services.rex.socketPath}";
  };
}
