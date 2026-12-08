# Managed so Rex's module can add its ssh guard (TERM=xterm-rex only to hosts
# that know it); it skips an unmanaged ~/.ssh/config.
{ ... }:
{
  programs.ssh = {
    enable = true;
    # Upstream's implicit defaults are deprecated.
    enableDefaultConfig = false;

    settings.thicc-server = {
      HostName = "thicc-server";
      User = "jr";
    };
  };
}
