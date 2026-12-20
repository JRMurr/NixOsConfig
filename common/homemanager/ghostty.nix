{
  pkgs,
  lib,
  osConfig,
  ...
}:
let
  gcfg = osConfig.myOptions.graphics;
in
{
  # Ghostty is Linux/macOS only here; gate it the same way kitty.nix does.
  # Configured regardless of myOptions.terminal: rextile uses it either way.
  config = lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin || gcfg.enable) {
    programs.ghostty = {
      enable = true;
      package = pkgs.ghostty;

      enableFishIntegration = true;
      enableBashIntegration = true;

      settings = {
        font-family = "FiraCode Nerd Font";
        command = "fish";
        scrollback-limit = 100000000; # bytes; kitty uses unlimited lines

        keybind = [
          "shift+enter=text:\\n"
        ];
      };
    };
  };
}
