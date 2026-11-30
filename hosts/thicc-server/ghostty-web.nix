# Ghostty in the browser, drawing terminals the Rex server owns. Replaces ttyd:
# sessions outlive a dropped websocket, and auth is Rex's (see rex.nix).
#
# The page is static. Caddy serves it rather than the module's Tailscale
# Service, which needs registering in the admin console.
{ config, ... }:
let
  cfg = config.services.ghostty-web-rex;
  inherit (config.myCaddy) domain;

  pageHost = "term.${domain}";
in
{
  services = {
    ghostty-web-rex = {
      enable = true;
      serverUrl = "https://rex.${domain}";
      tailscale.enable = false;

      theme = import ../../common/ghostty-web-theme.nix config.myOptions.theme.colors;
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
