{
  pkgs,
  lib,
  osConfig,
  ...
}:
let
  gcfg = osConfig.myOptions.graphics;

  isSelected = osConfig.myOptions.terminal == "ghostty";
in
{
  # Ghostty is Linux/macOS only here; gate it the same way kitty.nix does, and
  # only when it's the selected terminal.
  config = lib.mkIf ((pkgs.stdenv.hostPlatform.isDarwin || gcfg.enable) && isSelected) {
    programs.ghostty = {
      enable = true;
      package = pkgs.ghostty;

      enableFishIntegration = true;
      enableBashIntegration = true;

      settings = {
        font-family = "FiraCode Nerd Font";
        command = "fish";

        keybind = [
          "shift+enter=text:\\n"
        ];
      };
    };
  };
}
