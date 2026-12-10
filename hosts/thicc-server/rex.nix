# Rex server (beta). Module docs: the `rex` flake input's nixos-module.nix.
#
# Two ways in:
#   - rex.jrnet.win: Caddy -> Rex's Unix socket. Caddy can't hand Rex a
#     tailscale identity, so Caddy checks it instead via tailscale-nginx-auth
#     (whois on the client's tailnet address) and admits only `myCaddy.tailnetLogin`.
#   - thicc-server.<tailnet>.ts.net: Tailscale Serve, identified by Rex itself.
{ config, ... }:
let
  rexCfg = config.services.rex;
in
{
  services.rex = {
    enable = true;

    # Sessions run as me, not a dedicated `rex` user.
    user = "jr";

    tailscaleServe.enable = true;

    webSocketOriginPatterns = [ "https://rex.${config.myCaddy.domain}" ];
  };

  # Rex's socket is 0660 in group `rex`.
  users.users.caddy.extraGroups = [ rexCfg.group ];

  myCaddy.reverseProxies.rex = {
    upstream = "unix/${rexCfg.socketPath}";
    onlyMe = true;
  };
}
