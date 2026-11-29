# Ghostty in the browser, drawing terminals the Rex server owns. Replaces ttyd:
# sessions outlive a dropped websocket, and auth is Rex's (see rex.nix).
#
# The page is static. Caddy serves it rather than the module's Tailscale
# Service, which needs registering in the admin console.
{ config, ... }:
let
  cfg = config.services.ghostty-web-rex;
  inherit (config.myCaddy) domain;
  c = config.myOptions.theme.colors;

  pageHost = "term.${domain}";
in
{
  services = {
    ghostty-web-rex = {
      enable = true;
      serverUrl = "https://rex.${domain}";
      tailscale.enable = false;

      # Catppuccin's own terminal mapping.
      theme = {
        background = c.base;
        foreground = c.text;
        cursor = c.rosewater;
        cursorAccent = c.base;
        selectionBackground = c.surface2;
        selectionForeground = c.text;
        black = c.surface1;
        inherit (c)
          red
          green
          yellow
          blue
          ;
        magenta = c.pink;
        cyan = c.teal;
        white = c.subtext1;
        brightBlack = c.surface2;
        brightRed = c.red;
        brightGreen = c.green;
        brightYellow = c.yellow;
        brightBlue = c.blue;
        brightMagenta = c.pink;
        brightCyan = c.teal;
        brightWhite = c.subtext0;
      };
    };

    # The page's websockets to Rex carry this origin.
    rex.webSocketOriginPatterns = [ "https://${pageHost}" ];

    caddy.virtualHosts.${pageHost} = {
      useACMEHost = domain;
      extraConfig = ''
        root * ${cfg.package}
        file_server
      '';
    };
  };
}
