{ pkgs, ... }:
let
  toml = pkgs.formats.toml { };
in
{
  # Code review TUI. The pinned home-manager has no programs.tuicr yet.
  home.packages = [ pkgs.tuicr ];

  xdg.configFile."tuicr/config.toml".source = toml.generate "tuicr-config.toml" {
    # Show agent edits as they land, without `:e`.
    diff_watch_interval_ms = 1000;

    # Staged = reviewed: mark staged and unstaged lines in `tuicr -w`.
    staged_markers = true;

    wrap = true;

    # Also in narrow panes (patched in pkgs/overlay.nix).
    show_file_list = true;
  };
}
