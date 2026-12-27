# rextile: each Rex block a rextile-term window, tiled by Hyprland, one special
# workspace per Rex tab. Its binds live in ./hyprland/binds.nix. The module itself comes
# in through home-manager.sharedModules (flake.nix).
{ osConfig, ... }:
{
  services.rextile = {
    enable = osConfig.myOptions.rextile.enable;
    mount.enable = true;
    # As Ghostty shows it (./ghostty.nix), at its 13 pt.
    term = {
      font = "FiraCode Nerd Font";
      fontSize = 17;
    };
    settings.server = "unix://${osConfig.services.rex.socketPath}";
  };
}
