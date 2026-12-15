{
  pkgs,
  lib,
  inputs,
  config,
  ...
}:
let
  gcfg = config.myOptions.graphics;

  # Browser-based review UI, so it is useless on headless hosts.
  jj-stamp = inputs.jj-stamp.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # `git pull` for jj: fetch, then carry @ onto the new head of the bookmark
  # it sits on.
  jj-pull = pkgs.writeShellApplication {
    name = "jj-pull";
    runtimeInputs = [ config.programs.jujutsu.package ];
    text = ''
      bookmarks=$(jj log --no-graph -r @- -T 'local_bookmarks.map(|b| b.name()).join("\n")')

      if [ -z "$bookmarks" ]; then
        echo "jj pull: @- has no bookmark" >&2
        exit 1
      fi

      if [ "$(echo "$bookmarks" | wc -l)" -gt 1 ]; then
        echo "jj pull: @- has several bookmarks: $(echo "$bookmarks" | tr '\n' ' ')" >&2
        exit 1
      fi

      jj git fetch
      jj rebase -r @ -d "\"$bookmarks\""
    '';
  };
in
{
  home.packages = [
    pkgs.difftastic # `jj dft`
    pkgs.mergiraf # `jj resolve --tool mergiraf`; jj ships its tool config
    jj-pull
  ]
  ++ lib.optionals gcfg.enable [ jj-stamp ];

  programs.jujutsu = {
    enable = true;

    # `jj diff` stays on the default formatter: agents and tuicr read it.
    settings.aliases = {
      sync = [
        "util"
        "exec"
        "--"
        "sh"
        "-c"
        "jj git fetch && jj rebase -b @ -d 'trunk()' --skip-emptied"
      ];
      pull = [
        "util"
        "exec"
        "--"
        "jj-pull"
      ];
      tug = [
        "bookmark"
        "move"
        "--from"
        "heads(::@ & bookmarks() & mutable())"
        "--to"
        "closest_pushable(@)"
      ];
      dft = [
        "diff"
        "--tool"
        "difft"
      ];
    };

    settings.revset-aliases = {
      # Nearest ancestor worth pushing: described, and non-empty unless a merge.
      "closest_pushable(to)" = ''heads(::to & mutable() & ~description(exact:"") & (~empty() | merges()))'';

      # Whole mutable stacks around x, plus the commit each forks from.
      "stack(x)" = "ancestors(reachable(x, mutable()), 2)";
    };

    # Your own stacks and trunk, not every coworker's branch.
    settings.revsets.log = "stack(mine() | @) | trunk() | @";

    # `jj git push` refuses these.
    settings.git.private-commits = ''description(glob-i:"wip:*") | description(glob-i:"dnl:*")'';

    # Track trunk on `jj git init` in an existing repo; clone already does.
    settings.remotes.origin.auto-track-bookmarks = "main | master";

    # Names for `jj git push -c`.
    settings.templates.git_push_bookmark = ''"jr/" ++ change_id.short()'';

    # Other workspaces catch up after a rewrite instead of going stale.
    settings.snapshot.auto-update-stale = true;

    # `jj diff '~lock'`
    settings.fileset-aliases.lock = ''root-glob:"**/flake.lock" | root-glob:"**/Cargo.lock"'';

    # Same identity as common/homemanager/git. Commit signing is intentionally
    # not configured here, unlike git.
    settings.user = {
      name = "John Murray";
      email = "5672686+JRMurr@users.noreply.github.com";
    };
  };

  programs.jjui = {
    enable = true;
  };
}
