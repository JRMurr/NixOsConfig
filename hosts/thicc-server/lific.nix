# Lific: issue tracker for agents. Agents use it over MCP, I use the web UI.
#
# Bootstrap, once, after the first deploy: `dev lific bootstrap` on
# thicc-server, in `nix develop`. The first start needs an admin, or Lific
# refuses rather than opening signup to whoever loads the page first.
#
# Admin CLI: `sudo -u lific lific --config /var/lib/lific/lific.toml <command>`.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  port = 3456;
  paths = import ./lific-paths.nix;
  publicUrl = "https://lific.${config.myCaddy.domain}";
  configFile = (pkgs.formats.toml { }).generate "lific.toml" settings;

  settings = {
    server = {
      # Only Caddy reaches it.
      host = "127.0.0.1";
      inherit port;
      public_url = publicUrl;
      cors_origins = [ publicUrl ];
      trusted_proxies = [ "127.0.0.1" ];
    };
    database.path = paths.dbPath;
    auth = {
      required = true;
      allow_signup = false;
    };
  };
in
{
  users.users.lific = {
    isSystemUser = true;
    group = "lific";
    home = paths.stateDir;
  };
  users.groups.lific = { };

  environment.systemPackages = [ pkgs.lific ];

  systemd.services.lific = {
    description = "Lific issue tracker";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    restartTriggers = [ configFile ];

    serviceConfig = {
      User = "lific";
      Group = "lific";
      # --init-if-missing creates the database on first boot, from the
      # bootstrap env file; a no-op afterwards.
      # Not /etc/lific: every user's `lific` reads that and fails, since the
      # file must be owner-only. Copied, not linked: Lific refuses a symlink
      # and chmods a file others can read.
      ExecStartPre = "${pkgs.coreutils}/bin/install -m 0600 ${configFile} ${paths.configPath}";
      ExecStart = "${lib.getExe pkgs.lific} --config ${paths.configPath} start --init-if-missing";
      EnvironmentFile = "-${paths.bootstrapEnv}";
      StateDirectory = "lific";
      StateDirectoryMode = "0700";
      WorkingDirectory = paths.stateDir;
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 5;

      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
    };
  };

  myCaddy.reverseProxies.lific = {
    upstream = "127.0.0.1:${toString port}";
  };
}
