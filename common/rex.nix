# A Rex server on /run/rex/server.sock. With `tailnet.enable`, also on the
# tailnet, and the Ghostty web terminal for it on localhost:
#
#   http://localhost:<myOptions.rex.pagePort>
#
# Rex listens through Tailscale Serve, which hands it the caller's identity, so
# only my tailnet login gets in; a plain localhost listener could not tell
# callers apart. The page is static, so it can live on localhost and still
# reach Rex at the host's tailnet name. thicc-server sets both up itself
# (hosts/thicc-server/rex.nix, ghostty-web.nix).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.myOptions.rex;
  rexCfg = config.services.rex;

  pageOrigins = map (host: "http://${host}:${toString cfg.pagePort}") [
    "localhost"
    "127.0.0.1"
  ];

  # admin off: no second admin endpoint to clash with a host's own Caddy.
  # no-cache: the store dates every file 1970, and a browser would otherwise
  # keep an old page across rebuilds.
  caddyfile = pkgs.writeText "ghostty-web-page.Caddyfile" ''
    {
    	admin off
    	auto_https off
    	persist_config off
    }

    ${lib.concatStringsSep ", " pageOrigins} {
    	bind 127.0.0.1
    	root * ${config.services.ghostty-web-rex.package}
    	header Cache-Control no-cache
    	file_server
    }
  '';
in
{
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        services.rex = {
          enable = true;
          # Sessions run as me, not a dedicated `rex` user.
          user = "jr";
        };
      }

      (lib.mkIf cfg.tailnet.enable {
        services.rex = {
          tailscaleServe.enable = true;
          webSocketOriginPatterns = pageOrigins;
        };

        services.ghostty-web-rex = {
          enable = true;
          serverUrl = "https://${cfg.tailnetHost}.${config.myOptions.tailscale.tailNetName}:${toString rexCfg.tailscaleServe.httpsPort}";
          tailscale.enable = false;
          theme = import ./ghostty-web-theme.nix config.myOptions.theme.colors;
        };

        systemd.services.ghostty-web-page = {
          description = "Ghostty web terminal on localhost";
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          environment = {
            XDG_DATA_HOME = "%S/ghostty-web-page";
            XDG_CONFIG_HOME = "%S/ghostty-web-page";
          };
          serviceConfig = {
            ExecStart = "${lib.getExe pkgs.caddy} run --adapter caddyfile --config ${caddyfile}";
            DynamicUser = true;
            StateDirectory = "ghostty-web-page";
            Restart = "on-failure";
          };
        };
      })
    ]
  );
}
