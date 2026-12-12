# Proves homedash can run its jobs and nothing else:
#   1. the page starts a configured job and shows its steps finishing
#   2. it stops a running job, and shows a job's next timer run
#   3. a start without htmx's header is refused (cross-site forms can't set it)
#   4. it lists processes and failed units, and browses unit logs
#   5. its user can't start or stop a unit outside `jobs`
#
# (5) is the important half: the polkit rule is what keeps a page button from
# being a root shell.
_:
let
  url = "http://127.0.0.1:8090";
  post = path: "curl -sf -X POST -H 'HX-Request: true' ${url}${path}";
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
          timer = "demo.timer";
          steps = [
            "first"
            "second"
          ];
        }
        {
          unit = "sleeper.service";
          label = "Sleeper";
        }
      ];
    };

    systemd = {
      services = {
        demo = {
          serviceConfig.Type = "oneshot";
          script = ''
            echo "==> first"
            echo "OK: first"
            echo "==> second"
            echo "FAILED: second"
          '';
        };

        sleeper = {
          serviceConfig.Type = "oneshot";
          script = "sleep 600";
        };

        forbidden = {
          serviceConfig.Type = "oneshot";
          script = "sleep 600";
        };

        broken = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig.Type = "oneshot";
          script = "exit 1";
        };
      };

      timers.demo = {
        wantedBy = [ "timers.target" ];
        timerConfig.OnCalendar = "2099-01-01";
      };
    };
  };

  testScript = ''
    machine.wait_for_unit("homedash.service")
    machine.wait_for_open_port(8090)

    with subtest("serves links and the job"):
        page = machine.succeed("curl -sf ${url}/")
        assert "https://lific.example" in page, page
        assert "Demo" in page, page

    with subtest("shows the next timer run"):
        machine.wait_until_succeeds("curl -sf ${url}/ | grep 'next run Thu Jan 1, 00:00' > /dev/null")

    with subtest("refuses a start without HX-Request"):
        code = machine.succeed("curl -s -o /dev/null -w '%{http_code}' -X POST ${url}/jobs/0/start")
        assert code == "403", f"expected 403, got {code}"

    with subtest("starts its job and shows the steps"):
        machine.succeed("${post "/jobs/0/start"}")
        machine.wait_until_succeeds("journalctl -u demo.service | grep -q 'FAILED: second'")
        machine.wait_until_succeeds("curl -sf ${url}/ | grep 'step-success' > /dev/null")
        machine.succeed("curl -sf ${url}/ | grep 'step-error' > /dev/null")
        machine.succeed("curl -sf ${url}/ | grep 'took ' > /dev/null")

    with subtest("stops a running job"):
        machine.succeed("${post "/jobs/1/start"}")
        machine.wait_until_succeeds("systemctl show --property=ActiveState --value sleeper.service | grep -q activating")
        machine.wait_until_succeeds("curl -sf ${url}/ | grep '/jobs/1/stop' > /dev/null")
        machine.succeed("${post "/jobs/1/stop"}")
        machine.wait_until_fails("systemctl is-active sleeper.service")

    with subtest("shows processes with their owners"):
        machine.wait_until_succeeds("curl -sf ${url}/ | grep '>homedash</td>' > /dev/null")
        machine.succeed("curl -sf ${url}/ | grep '>root</td>' > /dev/null")

    with subtest("lists failed units"):
        machine.wait_until_succeeds("curl -sf ${url}/ | grep 'broken.service' > /dev/null")

    with subtest("browses units and their logs"):
        machine.succeed("curl -sf '${url}/units?kind=all' | grep 'demo.service' > /dev/null")
        machine.succeed("curl -sf '${url}/units/list?q=dem' | grep 'demo.service' > /dev/null")
        stream = machine.succeed("timeout 3 curl -sN '${url}/units/log?unit=demo.service&grep=second' || true")
        assert "event: reset" in stream and "FAILED: second" in stream, stream
        assert "OK: first" not in stream, stream

    with subtest("refuses a unit name that could be an option"):
        code = machine.succeed("curl -s -o /dev/null -w '%{http_code}' '${url}/units/log?unit=--help'")
        assert code == "400", f"expected 400, got {code}"

    with subtest("a closed log stops its journalctl"):
        before = int(machine.succeed("pgrep -c -u homedash journalctl || true").strip() or 0)
        machine.succeed("timeout 2 curl -sN '${url}/units/log?unit=demo.service' > /dev/null || true")
        machine.wait_until_succeeds(f"test $(pgrep -c -u homedash journalctl || true) -le {before}")

    with subtest("stops promptly with a page open"):
        machine.succeed("curl -sN ${url}/events > /dev/null 2>&1 &")
        machine.succeed("timeout 10 systemctl stop homedash.service")
        machine.succeed("systemctl start homedash.service")
        machine.wait_for_open_port(8090)

    with subtest("can't start or stop anything else"):
        machine.fail("runuser -u homedash -- systemctl start forbidden.service")
        machine.succeed("systemctl start --no-block forbidden.service")
        machine.wait_until_succeeds("systemctl show --property=ActiveState --value forbidden.service | grep -q activating")
        machine.fail("runuser -u homedash -- systemctl stop forbidden.service")
        machine.succeed("runuser -u homedash -- systemctl start demo.service")
  '';
}
