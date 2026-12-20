{ config, lib, ... }:
with lib;
{
  imports = [
    ./llm.nix
    ./monitor.nix
    ./containers.nix
    ./tailscale.nix
    ./users.nix
  ];

  options.myOptions = {
    graphics.enable = mkEnableOption "Enable graphics";

    terminal = mkOption {
      type = types.enum [
        "kitty"
        "ghostty"
      ];
      default = "kitty";
      description = "Which terminal emulator the window manager launches (mod+RETURN and the scratchpad workspace).";
    };

    lock.enable = mkEnableOption "Enable auto lock";

    redShift.disable = mkEnableOption "disable redShift";

    gestures.enable = mkEnableOption "Enable gestures";

    containers.enable = mkEnableOption "Enable nixos-defined containers";

    networkShares.enable = mkEnableOption "enable network shares";

    musicPrograms.enable = mkEnableOption "enable network shares";

    waypipe.enable = mkEnableOption "waypipe, to forward Wayland windows over ssh (e.g. to the Steam Frame)";

    rex = {
      enable = mkEnableOption "a Rex server, local on /run/rex/server.sock (common/rex.nix)";

      tailnet.enable = mkOption {
        type = types.bool;
        default = true;
        description = "Also serve Rex on the tailnet, with the Ghostty web terminal for it on localhost. Off leaves only the local socket.";
      };

      tailnetHost = mkOption {
        type = types.str;
        default = config.networking.hostName;
        defaultText = literalExpression "config.networking.hostName";
        description = "This machine's tailnet device name, when it differs from the hostname (thicc-server is thicc-server-1).";
      };

      pagePort = mkOption {
        type = types.port;
        default = 7298;
        description = "Port the web terminal is served on, at http://localhost:<pagePort>.";
      };
    };

    rexRune.enable = mkEnableOption "Rex Rune, an unofficial Linux Rex client (common/rex-rune.nix)";

    hyprRex.enable = mkEnableOption "hypr-rex, Rex blocks as Hyprland windows: the daemon (common/homemanager/hypr-rex.nix) and Rex-aware binds (common/homemanager/hyprland)";

    iets.enable = mkOption {
      type = types.bool;
      default = true;
      description = "Put iets in front of Nix (common/iets.nix).";
    };

    nixLd.enable = mkEnableOption "nix-ld, to run prebuilt dynamically linked binaries (e.g. Claude Desktop remote CLI)";

    laptop = mkEnableOption "this host is a laptop (enables battery widget, etc.)";

    git.signing.enable = mkOption {
      type = types.bool;
      default = false;
      description = "Sign git commits and tags by default.";
    };
  };
}
