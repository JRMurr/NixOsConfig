# Proves common/sudo.nix lets jr skip the password for rebuilds and nothing else:
#   1. the passwordless commands are exactly the ones listed here
#   2. nh's root step runs without a password, through nh-sudo
#   3. near misses (other nh commands, `env`, other users) are refused
#
# (3) is the important half: nh asks for `sudo env ...`, and a rule for that would
# be a root shell.
{ pkgs, lib, ... }:
let
  nh = lib.getExe pkgs.nh;
  passwordless = [
    "${pkgs.nixos-rebuild}/bin/nixos-rebuild"
    "/run/current-system/sw/bin/nixos-rebuild"
    "${nh} __privileged *"
  ];
  wheelUser = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    password = "hunter2";
  };
in
{
  name = "sudo";

  nodes.machine = {
    imports = [ ../common/sudo.nix ];

    programs.nh.enable = true;
    system.switch.enable = true; # off in VM tests; nh runs switch-to-configuration
    users.users = {
      jr = wheelUser;
      alice = wheelUser;
    };
  };

  testScript = ''
    import json
    import shlex

    NH = "${nh}"
    NH_SUDO = "/run/current-system/sw/bin/nh-sudo"
    PASSWORDLESS = json.loads('${builtins.toJSON passwordless}')

    machine.wait_for_unit("multi-user.target")
    system = machine.succeed("readlink -f /run/current-system").strip()

    # What nh sends to activate a system, here the running one as a dry run.
    request = json.dumps({
        "log_level": "info",
        "op": {
            "NixosActivate": {
                "action": "DryActivate",
                "switch_to_configuration": f"{system}/bin/switch-to-configuration",
                "system": system,
                "continue_on_activation_failure": False,
                "install_bootloader": False,
                "systemd_run": False,
                "nix_args": [],
            }
        },
    })


    def run_as(user, *command):
        inner = shlex.join(command) + " 2>&1 </dev/null"
        return machine.execute(f"su - {user} -c {shlex.quote(inner)}")


    def refused(user, *command):
        status, output = run_as(user, *command)
        # Not just any failure: sudo itself has to have asked for the password.
        assert status != 0 and "is required" in output and "sudo:" in output, (
            f"{user} was not asked for a password by {command}: {status} {output}"
        )


    with subtest("only the listed commands are passwordless"):
        rules = [
            line.split("NOPASSWD:", 1)[1]
            for line in machine.succeed("sudo -l -U jr").splitlines()
            if "NOPASSWD:" in line
        ]
        commands = [command.strip() for rule in rules for command in rule.split(",")]
        assert sorted(commands) == sorted(PASSWORDLESS), commands
        assert "NOPASSWD" not in machine.succeed("sudo -l -U alice")

    with subtest("nh uses nh-sudo in a login session"):
        status, output = run_as("jr", "printenv", "NH_ELEVATION_STRATEGY")
        assert output.strip() == NH_SUDO, output

    with subtest("nh's root step needs no password"):
        status, output = run_as(
            "jr", NH_SUDO, "env", "USER=jr", NH, "__privileged", request
        )
        assert status == 0, output

    with subtest("everything else needs the password"):
        refused("jr", "sudo", "-n", "true")
        refused("jr", "sudo", "-n", "env", "true")
        refused("jr", "sudo", "-n", "env", "USER=jr", NH, "__privileged", request)
        refused("jr", "sudo", "-n", "sh", "-c", f"{NH} __privileged x")
        refused("jr", "sudo", "-n", NH)
        refused("jr", "sudo", "-n", NH, "clean", "all")
        refused("jr", "sudo", "-n", NH, "os", "switch", "__privileged", "x")

    with subtest("nh-sudo adds no privileges of its own"):
        refused("jr", NH_SUDO, "true")
        refused("jr", NH_SUDO, "env", "USER=jr", NH, "clean", "all")
        refused("jr", NH_SUDO, "env", "USER=jr", "sh", "__privileged")

    with subtest("another wheel user gets none of it"):
        refused("alice", "sudo", "-n", NH, "__privileged", request)
        refused("alice", "sudo", "-n", "nixos-rebuild", "--help")
  '';
}
