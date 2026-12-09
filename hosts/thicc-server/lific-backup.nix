# Litestream: continuous backup of the Lific database (lific.nix).
# The replica target is set by the importer: R2 in production (lific-r2.nix),
# a local directory in tests/lific-backup.nix.
#
# Restore: stop lific, then as lific
#   litestream restore -config /etc/litestream.yml -o <out> /var/lib/lific/lific.db
# with the credentials exported, and move <out> over the database.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.lificBackup;
  paths = import ./lific-paths.nix;

  # Each credential file holds one value; export it under its name so the
  # config's $VARS expand.
  start = pkgs.writeShellScript "litestream-start" ''
    ${lib.concatMapStrings (name: ''
      ${name}="$(< "$CREDENTIALS_DIRECTORY/${name}")"
      export ${name}
    '') (lib.attrNames cfg.credentials)}
    exec ${lib.getExe config.services.litestream.package} replicate
  '';
in
{
  options.lificBackup = {
    replica = lib.mkOption {
      type = lib.types.attrs;
      description = "Litestream replica config for the Lific database. $VARS expand from credentials.";
    };

    credentials = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = { };
      description = "Variable name to the file holding its value.";
    };
  };

  config = {
    services.litestream = {
      enable = true;
      settings.dbs = [
        {
          path = paths.dbPath;
          inherit (cfg) replica;
        }
      ];
    };

    systemd.services.litestream = {
      after = [ "lific.service" ];
      serviceConfig = {
        # The database directory is 0700 lific.
        User = lib.mkForce "lific";
        Group = lib.mkForce "lific";
        LoadCredential = lib.mapAttrsToList (name: file: "${name}:${file}") cfg.credentials;
        ExecStart = lib.mkForce start;
      };
    };
  };
}
