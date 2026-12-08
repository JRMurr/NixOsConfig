# Binary cache for the tailnet, replacing the old attic setup.
#
# Harmonia serves this machine's own /nix/store, so there is no push step:
# whatever the nightly job below builds is immediately available to the other
# hosts. Caddy fronts it at cache.jrnet.win (see caddy/reverse-proxies.nix).
#
# The same nightly job bumps flake.lock. It only pushes an update that still
# evaluates on every cached host, so a broken nixpkgs bump never reaches the
# laptops, and the run that accepts an update also warms the cache with the
# closure those laptops will pull.
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  # wsl is deliberately absent: it does not evaluate on its own (see SESSION.md),
  # so gating updates on it would block every update forever.
  cachedHosts = [
    "framework"
    "desktop"
    "thicc-server"
    "graphicalIso"
  ];

  # `secrets` is a private repo, bumped deliberately via ./updateSecrets.sh, and
  # auto-updating it would need a second read-only credential. `self` is not a
  # real input and `nix flake update` rejects it.
  updatableInputs = lib.subtractLists [ "self" "secrets" ] (builtins.attrNames inputs);

  # Over ssh with the agenix deploy key, so a key problem fails the whole run
  # loudly rather than leaving it quietly building but never pushing.
  repoUrl = "git@github.com:JRMurr/NixOsConfig.git";

  # The deploy key cannot read the private `secrets` repo, so evals and builds
  # take it from this local checkout instead, pinned to the locked rev so the
  # closures match what the other hosts build. Fails if the checkout lacks that
  # rev: pull it after ./updateSecrets.sh.
  secretsCheckout = "/home/jr/code/nix-secrets";
  overrideSecrets = ''--override-input secrets "$secretsRef"'';

  stateDir = "/var/lib/nix-cache-build";
  checkoutDir = "${stateDir}/repo";
  updateLog = "${stateDir}/flake-update.log";

  # Every build gets an --out-link here, which nix registers as an indirect GC
  # root. Without this, `nh clean` reclaims the closures and the cache empties.
  gcrootDir = "${stateDir}/gcroots";

  # Lower is preferred. cache.nixos.org is 40, so ours wins.
  cachePriority = 30;

  flakeRef = host: "${checkoutDir}#nixosConfigurations.${host}.config.system.build.toplevel";

  # Cheap gate. Catches most of what a bad bump does -- renamed options, dropped
  # packages, module type errors -- in seconds rather than hours of building.
  evalHost = host: ''
    if ! nix eval ${overrideSecrets} --raw "${flakeRef host}.drvPath" > /dev/null; then
      echo "EVAL FAILED: ${host}" >&2
      evalOk=0
    fi
  '';

  # --keep-going: one broken derivation shouldn't cost us the whole host's worth
  # of cacheable paths. Everything not depending on the failure still gets built,
  # and nix still exits non-zero so the host is reported as failed.
  buildRef = name: ref: ''
    echo "==> ${name}"
    if ! nix build ${overrideSecrets} --keep-going --out-link "${gcrootDir}/${name}" '${ref}'; then
      echo "FAILED: ${name}" >&2
      failed=1
    fi
  '';

  buildHost = host: buildRef host (flakeRef host);

  # The Frame is standalone home-manager and aarch64, so it needs its own ref.
  # Building it here is what keeps `nixRe` on the Frame cheap: the generation is
  # already in this store by the time the Frame offloads to it, so the build
  # turns into a copy instead of an emulated compile (hosts/frame/README.md).
  # Harmonia does not help there -- cache.jrnet.win only resolves on the tailnet.
  #
  # Deliberately absent from the eval gate above: an aarch64-only eval break
  # should not hold back lock updates for the hosts people actually use.
  frameRef = "${checkoutDir}#homeConfigurations.\"steamos@frame\".activationPackage";

  updatePhase = ''
    updateFailed=0
    lockBefore=$(sha256sum flake.lock)

    echo "==> updating flake inputs"
    nix flake update ${lib.concatStringsSep " " updatableInputs} 2>&1 | tee ${updateLog} || true

    if [ "$(sha256sum flake.lock)" = "$lockBefore" ]; then
      echo "flake.lock unchanged, nothing to push"
    else
      evalOk=1
      ${lib.concatMapStringsSep "\n" evalHost cachedHosts}

      if [ "$evalOk" = 1 ]; then
        git commit -q flake.lock \
          -m "flake.lock: automated update" \
          -m "$(grep '^•' ${updateLog} || true)"
        git push origin HEAD:main
        echo "pushed flake.lock update"
      else
        echo "eval gate failed, keeping the previous lock" >&2
        git checkout -- flake.lock
        updateFailed=1
      fi
    fi
  '';
in
{
  age.secrets = {
    harmonia-key.file = "${inputs.secrets}/secrets/harmonia-key.age";
    # Write access to NixOsConfig, used only to push the nightly flake.lock bump.
    nixos-config-deploy-key.file = "${inputs.secrets}/secrets/nixos-config-deploy-key.age";
  };

  # rex-rune (common/rex-rune.nix) ships prebuilt from upstream's cachix. Only
  # this host trusts it: the nightly build below fetches the binary, and the
  # hosts that run it pull the result through harmonia. Hits only while the
  # input keeps its own nixpkgs.
  # Same for iets (common/iets.nix) from numtide's cache, and tix.
  nix.settings = {
    substituters = [
      "https://rex-rune.cachix.org"
      "https://cache.numtide.com"
      "https://tix.cachix.org"
    ];
    trusted-public-keys = [
      "rex-rune.cachix.org-1:a4YAUumUdnqntmKL5x1x7tg5v6JQ7Th2S8oBIZlO71E="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "tix.cachix.org-1:fNjRQBXWiObsibGGa6vlqegR+f1E/PIYEoKy0Qkr3Eo="
    ];
  };

  services.harmonia.cache = {
    enable = true;
    # Loaded through systemd LoadCredential, which reads the file as root before
    # the unit drops to the harmonia user, so agenix's default 0400 root:root is fine.
    signKeyPaths = [ config.age.secrets.harmonia-key.path ];
    settings = {
      # Caddy is the only thing that should reach this directly.
      bind = "127.0.0.1:5000";
      priority = cachePriority;
    };
  };

  systemd.timers.nix-cache-build = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "daily";
      RandomizedDelaySec = "30m";
      Persistent = true;
      Unit = "nix-cache-build.service";
    };
  };

  # sudo systemctl start nix-cache-build.service
  systemd.services.nix-cache-build = {
    onFailure = [ "notify-failure@nix-cache-build.service" ];

    path = [
      pkgs.git
      pkgs.jq
      pkgs.openssh # the `secrets` flake input is fetched over ssh
      config.nix.package
    ];

    environment = {
      HOME = stateDir;
      XDG_CONFIG_HOME = "${stateDir}/config";
      GIT_SSH_COMMAND = "ssh -i ${config.age.secrets.nixos-config-deploy-key.path} -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new";
    };

    script = ''
      set -eu

      rm -rf ${checkoutDir}
      git clone ${repoUrl} ${checkoutDir}
      cd ${checkoutDir}
      git config user.name "thicc-server"
      git config user.email "nix-cache-build@thicc-server"

      mkdir -p ${gcrootDir}

      # libgit2 refuses a repo owned by another user (jr) unless trusted.
      git config --global --replace-all safe.directory ${secretsCheckout}
      secretsRef="git+file://${secretsCheckout}?rev=$(jq -r .nodes.secrets.locked.rev flake.lock)"

      ${updatePhase}

      failed=0
      ${lib.concatMapStringsSep "\n" buildHost cachedHosts}
      ${buildRef "frame" frameRef}

      rm -rf ${checkoutDir}

      # Build every host even if one breaks, but still report failure so a
      # silently rotting cache shows up in `systemctl status`.
      #
      # A rejected update counts as failure too. The lock is safely rolled back
      # either way, but a bump that stops evaluating is exactly the thing worth
      # being told about, and failing is what fires the onFailure notification.
      exit $(( failed || updateFailed ))
    '';

    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "nix-cache-build";
      WorkingDirectory = stateDir;
    };
  };
}
