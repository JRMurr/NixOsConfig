# Proves the thicc-server Lific service comes up the way it is deployed:
#   1. it refuses to start before the one-time admin bootstrap
#   2. after it, the UI serves, /mcp demands a credential, and the public
#      host name Caddy forwards is accepted
#
# (1) matters because a first boot without an admin would open signup to
# whoever reaches the page first.
_:
let
  port = 3456;
  url = "http://127.0.0.1:${toString port}";
  publicHost = "lific.jrnet.win";
  paths = import ../hosts/thicc-server/lific-paths.nix;
in
{
  name = "lific";

  nodes.machine = {
    imports = [
      ../hosts/thicc-server/caddy/options.nix
      ../hosts/thicc-server/lific.nix
    ];
  };

  testScript = ''
    import json

    machine.wait_for_unit("multi-user.target")

    with subtest("refuses to start without the admin bootstrap"):
        machine.wait_until_succeeds("systemctl show -p NRestarts lific | grep -qv 'NRestarts=0'")
        machine.fail("curl -sf ${url}/")

    machine.succeed(
        "printf 'LIFIC_INIT_ADMIN_NAME=Test Admin\\nLIFIC_INIT_ADMIN_PASSWORD=a-long-test-password\\n'"
        " > ${paths.bootstrapEnv}"
    )
    machine.succeed("systemctl restart lific")
    machine.wait_for_open_port(${toString port})

    with subtest("serves the web UI"):
        machine.wait_until_succeeds("curl -sf ${url}/ | grep -qi '<html'")

    with subtest("/mcp needs a credential via the public host name"):
        code = machine.succeed(
            "curl -s -o /dev/null -w '%{http_code}' -X POST"
            " -H 'Host: ${publicHost}' -H 'Content-Type: application/json'"
            " -d '{}' ${url}/mcp"
        )
        assert code == "401", f"expected 401, got {code}"

    with subtest("admin CLI reaches the instance"):
        # JSON when piped; the username is derived from the display name.
        users = json.loads(machine.succeed("sudo -u lific lific --config ${paths.configPath} user list"))
        assert [(u["username"], u["is_admin"]) for u in users] == [("test-admin", True)], users
  '';
}
