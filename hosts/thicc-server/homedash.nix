# Home page at home.jrnet.win: a link to every reverse proxy, machine metrics,
# and the cache jobs (registered in nix-cache.nix).
{ config, lib, ... }:
let
  caddy = config.myCaddy;

  hidden = [
    # Not pages a person opens.
    "home"
    "cache"
    # Broken for now.
    "santa"
    "music"
    "pihole"
    "rex"
  ];

  # Not behind Caddy: reached directly over the tailnet.
  external = [
    {
      name = "jetkvm";
      url = "http://thicc-jettkvm";
    }
  ];

  proxied = lib.mapAttrsToList (name: proxy: {
    inherit name;
    url = "https://${proxy.prefix}.${caddy.domain}";
  }) (lib.filterAttrs (name: proxy: proxy.enable && !(lib.elem name hidden)) caddy.reverseProxies);
in
{
  imports = [ ../../pkgs/homedash/module.nix ];

  services.homedash = {
    enable = true;
    links = proxied ++ external;
  };

  # It starts jobs, so only me.
  myCaddy.reverseProxies.home = {
    upstream = config.services.homedash.listen;
    onlyMe = true;
  };
}
