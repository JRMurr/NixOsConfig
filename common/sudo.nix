{
  config,
  pkgs,
  lib,
  ...
}:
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
        ];

      }
    ];
  };
}
