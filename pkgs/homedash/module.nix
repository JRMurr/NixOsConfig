# homedash: links, machine metrics, and buttons that start systemd jobs.
#
# The service may start exactly the units in `jobs` (a polkit rule), and
# reads their logs through journal group membership. Nothing else.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.homedash;
  user = "homedash";

  units = map (job: job.unit) cfg.jobs;

  configFile = pkgs.writeText "homedash.json" (
    builtins.toJSON {
      inherit (cfg) listen links jobs disks;
      assets = cfg.package.assets;
    }
  );

  link = lib.types.submodule {
    options = {
      name = lib.mkOption { type = lib.types.str; };
      url = lib.mkOption { type = lib.types.str; };
    };
  };

  job = lib.types.submodule {
    options = {
      unit = lib.mkOption {
        type = lib.types.str;
        example = "nix-cache-build.service";
      };
      label = lib.mkOption { type = lib.types.str; };
      steps = lib.mkOption {
        type = with lib.types; listOf str;
        default = [ ];
        description = ''
          Steps shown as pending until the job reports them. The job prints
          `==> NAME`, `OK: NAME`, `FAILED: NAME` or `SKIP: NAME`; steps it
          reports that aren't listed here are appended.
        '';
      };
    };
  };
in
{
  options.services.homedash = {
    enable = lib.mkEnableOption "homedash";
    package = lib.mkPackageOption pkgs "homedash" { };

    listen = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1:8090";
    };

    links = lib.mkOption {
      type = lib.types.listOf link;
      default = [ ];
    };

    jobs = lib.mkOption {
      type = lib.types.listOf job;
      default = [ ];
      description = "Units the page can start.";
    };

    disks = lib.mkOption {
      type = with lib.types; listOf str;
      default = [ "/" ];
      description = "Mount points to show usage for. A hung network share stalls metrics.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.${user} = {
      isSystemUser = true;
      group = user;
      extraGroups = [ "systemd-journal" ];
    };
    users.groups.${user} = { };

    security.polkit.enable = true;
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        var units = ${builtins.toJSON units};
        if (action.id == "org.freedesktop.systemd1.manage-units"
            && subject.user == "${user}"
            && action.lookup("verb") == "start"
            && units.indexOf(action.lookup("unit")) >= 0) {
          return polkit.Result.YES;
        }
      });
    '';

    systemd.services.homedash = {
      description = "homedash home page";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      path = [ config.systemd.package ];

      serviceConfig = {
        ExecStart = "${lib.getExe cfg.package} ${configFile}";
        User = user;
        Group = user;
        Restart = "on-failure";

        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
      };
    };
  };
}
