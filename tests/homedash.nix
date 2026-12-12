# Proves homedash can run its jobs and nothing else:
#   1. the page starts a configured job and shows its steps finishing
#   2. a start without htmx's header is refused (cross-site forms can't set it)
#   3. its user can't start a unit outside `jobs`
#
# (3) is the important half: the polkit rule is what keeps a page button from
# being a root shell.
_:
let
  url = "http://127.0.0.1:8090";
  start = "curl -sf -X POST -H 'HX-Request: true' ${url}/jobs/0/start";
in
{
  name = "homedash";

  nodes.machine = {
    imports = [ ../pkgs/homedash/module.nix ];

    services.homedash = {
      enable = true;
      links = [
        {
          name = "lific";
          url = "https://lific.example";
        }
      ];
      jobs = [
        {
          unit = "demo.service";
          label = "Demo";
          steps = [
            "first"
            "second"
          ];
        }
      ];
    };

    systemd.services.demo = {
      serviceConfig.Type = "oneshot";
      script = ''
        echo "==> first"
        echo "OK: first"
        echo "==> second"
        echo "FAILED: second"
      '';
    };

    systemd.services.forbidden = {
      serviceConfig.Type = "oneshot";
      script = "true";
    };
  };

  testScript = ''
    machine.wait_for_unit("homedash.service")
    machine.wait_for_open_port(8090)

    with subtest("serves links and the job"):
        page = machine.succeed("curl -sf ${url}/")
        assert "https://lific.example" in page, page
        assert "Demo" in page, page

    with subtest("refuses a start without HX-Request"):
        code = machine.succeed("curl -s -o /dev/null -w '%{http_code}' -X POST ${url}/jobs/0/start")
        assert code == "403", f"expected 403, got {code}"

    with subtest("starts its job and shows the steps"):
        machine.succeed("${start}")
        machine.wait_until_succeeds("journalctl -u demo.service | grep -q 'FAILED: second'")
        machine.wait_until_succeeds("curl -sf ${url}/ | grep -q 'step-success'")
        machine.succeed("curl -sf ${url}/ | grep -q 'step-error'")

    with subtest("can't start anything else"):
        machine.fail("runuser -u homedash -- systemctl start forbidden.service")
        machine.succeed("runuser -u homedash -- systemctl start demo.service")
  '';
}
