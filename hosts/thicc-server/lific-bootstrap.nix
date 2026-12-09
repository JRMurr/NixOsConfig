# Creates Lific's first admin: prompts for a name and password, hands them to
# the service through a root-only env file, restarts it, and always deletes
# the file again. Reads answers from stdin, so the VM test can pipe them in.
{
  writeShellApplication,
  coreutils,
  systemd,
}:
let
  paths = import ./lific-paths.nix;
  startupTimeoutSecs = 30;
in
writeShellApplication {
  name = "lific-bootstrap";

  # Not sudo: it must come from /run/wrappers, which stays on PATH.
  runtimeInputs = [
    coreutils
    systemd
  ];

  text = ''
    env_file=${paths.bootstrapEnv}
    db=${paths.dbPath}

    die() {
      echo "lific-bootstrap: $*" >&2
      exit 1
    }

    # systemd's EnvironmentFile syntax: double quotes, with \ and " escaped.
    quote() {
      local value=''${1//\\/\\\\}
      printf '"%s"' "''${value//\"/\\\"}"
    }

    systemctl cat lific.service >/dev/null 2>&1 \
      || die "lific.service not found; run this on thicc-server"

    if sudo test -e "$db"; then
      die "already bootstrapped: $db exists"
    fi

    read -rp "Admin display name: " name
    [[ -n $name ]] || die "name is empty"

    read -rsp "Password: " password
    echo
    read -rsp "Confirm password: " confirm
    echo
    [[ -n $password ]] || die "password is empty"
    [[ $password == "$confirm" ]] || die "passwords differ"

    # The password must not outlive this run, whatever happens next.
    trap 'sudo rm -f "$env_file"' EXIT

    printf 'LIFIC_INIT_ADMIN_NAME=%s\nLIFIC_INIT_ADMIN_PASSWORD=%s\n' \
      "$(quote "$name")" "$(quote "$password")" \
      | sudo sh -c "umask 077; cat > $env_file"

    # Failed starts while waiting for this may have hit the start rate limit.
    sudo systemctl reset-failed lific
    sudo systemctl restart lific

    for _ in $(seq ${toString startupTimeoutSecs}); do
      if sudo test -e "$db" && systemctl is-active --quiet lific; then
        echo "Lific bootstrapped; sign in as the admin."
        exit 0
      fi
      sleep 1
    done

    journalctl -u lific -n 20 --no-pager >&2 || true
    die "lific did not come up within ${toString startupTimeoutSecs}s"
  '';
}
