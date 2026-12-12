# Rex survives `nixos-rebuild switch`: restarting it kills every terminal it
# hosts. Instead it records the unit it started from, and `rex-stale` (used by
# the starship prompt) reports when the current unit differs, i.e. a manual
# `systemctl restart rex` is due.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  unitPath = "/etc/systemd/system/rex.service";

  # Rex's runtime directory, owned by the service user and kept across restarts.
  startedFile = "/run/rex/started-unit";

  record = pkgs.writeShellScript "rex-record-unit" ''
    ${pkgs.coreutils}/bin/readlink -f ${unitPath} > ${startedFile}
  '';

  # Exits 0 inside a Rex pane whose server predates the current unit.
  stale = pkgs.writeShellApplication {
    name = "rex-stale";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      [ -n "''${REX_BLOCK:-}" ] || exit 1
      [ "$(readlink -f ${unitPath})" != "$(cat ${startedFile} 2>/dev/null)" ]
    '';
  };
in
{
  config = lib.mkIf config.services.rex.enable {
    systemd.services.rex = {
      restartIfChanged = false;
      serviceConfig.ExecStartPost = record;
    };

    environment.systemPackages = [ stale ];
  };
}
