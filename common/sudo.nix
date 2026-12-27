{
  config,
  pkgs,
  lib,
  ...
}:
let
  # nh elevates with `sudo env VAR=... nh __privileged <request>`. A sudo rule for
  # `env` would allow every command, so drop that part and allow only nh's.
  nhSudo = pkgs.writeShellApplication {
    name = "nh-sudo";
    text = ''
      command=("$@")

      while [[ "''${1:-}" == env || "''${1:-}" == *=* ]]; do
        shift
      done

      if [[ "''${2:-}" == __privileged ]]; then
        exec /run/wrappers/bin/sudo "$@"
      fi

      # Anything else, such as `nh clean`, still asks for a password.
      exec /run/wrappers/bin/sudo "''${command[@]}"
    '';
  };
in
{
  # Manage system units without a password (systemctl, systemctl-tui) and without
  # sudo, so an editor or pager they open runs as jr, not root.
  security.polkit = {
    enable = true;
    extraConfig = ''
      polkit.addRule(function(action, subject) {
        var actions = [
          "org.freedesktop.systemd1.manage-units",
          "org.freedesktop.systemd1.manage-unit-files",
          "org.freedesktop.systemd1.reload-daemon",
        ];
        if (subject.user == "jr" && actions.indexOf(action.id) >= 0) {
          return polkit.Result.YES;
        }
      });
    '';
  };

  environment.systemPackages = [ nhSudo ];
  environment.sessionVariables.NH_ELEVATION_STRATEGY = "/run/current-system/sw/bin/nh-sudo";

  security.sudo = {
    enable = true;

    extraRules = [
      {
        users = [ "jr" ];
        commands = [
          {
            command = "${pkgs.nixos-rebuild}/bin/nixos-rebuild";
            options = [ "NOPASSWD" ];
          }
          {
            # sudoers sad on symlink?
            command = "/run/current-system/sw/bin/nixos-rebuild";
            options = [ "NOPASSWD" ];
          }
          {
            command = "${lib.getExe config.programs.nh.package} __privileged *";
            options = [ "NOPASSWD" ];
          }
        ];

      }
    ];
  };
}
