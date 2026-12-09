# Proves Litestream backs up the Lific database and a restore gets it back.
# Replicates to a local directory; production points at R2
# (hosts/thicc-server/lific-r2.nix). Credentials go through the same
# file-per-variable path production uses.
{ pkgs, ... }:
let
  port = 3456;
  paths = import ../hosts/thicc-server/lific-paths.nix;
  replicaDir = "/var/lib/lific-replica";
  restored = "/tmp/restored.db";
  sqlite = "${pkgs.sqlite}/bin/sqlite3";
in
{
  name = "lific-backup";

  nodes.machine = {
    imports = [
      ../hosts/thicc-server/caddy/options.nix
      ../hosts/thicc-server/lific.nix
      ../hosts/thicc-server/lific-backup.nix
    ];

    lificBackup = {
      replica = {
        type = "file";
        path = "$REPLICA_DIR";
      };
      credentials.REPLICA_DIR = pkgs.writeText "replica-dir" "${replicaDir}\n";
    };

    systemd.tmpfiles.rules = [ "d ${replicaDir} 0700 lific lific -" ];
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target")

    machine.succeed(
        "printf 'LIFIC_INIT_ADMIN_NAME=Test Admin\\nLIFIC_INIT_ADMIN_PASSWORD=a-long-test-password\\n'"
        " > ${paths.bootstrapEnv}"
    )
    machine.succeed("systemctl restart lific")
    machine.wait_for_open_port(${toString port})

    with subtest("litestream runs as lific and replicates"):
        machine.wait_for_unit("litestream.service")
        user = machine.succeed("systemctl show -p User --value litestream").strip()
        assert user == "lific", user
        machine.wait_until_succeeds("find ${replicaDir} -type f | grep -q .")

    with subtest("restore matches the live database"):
        machine.succeed("systemctl stop lific")
        machine.succeed("sleep 3")
        machine.succeed("systemctl stop litestream")
        expected = machine.succeed("${sqlite} ${paths.dbPath} .dump")
        machine.succeed(
            "litestream restore -o ${restored} file://${replicaDir}"
        )
        actual = machine.succeed("${sqlite} ${restored} .dump")
        assert actual == expected, "restored dump differs"
        assert "test-admin" in actual
  '';
}
