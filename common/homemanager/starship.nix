{ lib, ... }:
{
  programs.starship = {
    enable = true;
    enableFishIntegration = true;
    enableBashIntegration = true;
    enableNushellIntegration = true;
    # enableTransience = true;
    settings = {
      # stolen from https://draculatheme.com/starship dont think its needed
      # aws.style = "bold #ffb86c";
      # cmd_duration.style = "bold #f1fa8c";
      # directory.style = "bold #50fa7b";
      # hostname.style = "bold #ff5555";
      # git_branch.style = "bold #ff79c6";
      # git_status.style = "bold #ff5555";
      # username = {
      #   format = "[$user]($style) on ";
      #   style_user = "bold #bd93f9";
      # };
      # character = {
      #   success_symbol = "[λ](bold #f8f8f2)";
      #   error_symbol = "[λ](bold #ff5555)";
      # };

      git_status = {
        stashed = "";
      };

      # Colocated jj repos also contain .git; check jj first so only jj shows.
      vcs.order = [
        "jj"
        "git"
        "hg"
        "pijul"
        "fossil"
      ];

      hg_branch = {
        disabled = false;
      };
      cmd_duration = {
        min_time = 500;
        show_milliseconds = true;
      };

      nix_shell.format = "via [$symbol]($style)";

      time = {
        disabled = false;
      };

      # Rex server needs a restart to pick up the current config (common/rex-restart.nix).
      custom.rex = {
        when = "rex-stale";
        shell = [ "sh" ];
        symbol = "󱍢󰑐"; # nf-md-google_downasaur, nf-md-refresh
        style = "bold yellow";
        format = "[$symbol]($style) ";
      };

      jobs.disabled = true;

      shell.disabled = false;
      # hostname.disabled = true;

      format =
        let
          # https://starship.rs/config/#prompt
          modules = [
            # displayed in order
            "shell" # moved this
            "username"
            "hostname"
            "localip"
            "shlvl"
            "singularity"
            "kubernetes"
            "directory"
            "vcsh"
            "vcs" # git/jj/hg/etc, first match in vcs.order
            "docker_context"
            "guix_shell"
            "nix_shell"
            "conda"
            "meson"
            "spack"
            "memory_usage"
            "aws"
            # "gcloud"
            "openstack"
            "azure"
            "env_var"
            "custom"
            "sudo"
            "time" # moved this
            "cmd_duration"
            "line_break"
            "jobs"
            "battery"
            # "time"
            "status"
            "os"
            "container"
            # "shell"
            "character"
          ];
        in
        lib.concatMapStrings (m: "$" + m) modules;

    };
  };
}
