{
  config,
  pkgs,
  ...
}:
let
  downloadUrl = "https://brawlonline.net/downloads/BrawlOnline.AppImage";

  # The launcher updates by replacing its own AppImage, so fetch it into $HOME
  # on first run instead of pinning it in the read-only store.
  brawlOnline = pkgs.writeShellApplication {
    name = "brawl-online";
    runtimeInputs = [
      pkgs.appimage-run
      pkgs.curl
      pkgs.libnotify
    ];
    text = ''
      dir="''${XDG_DATA_HOME:-$HOME/.local/share}/brawl-online"
      app="$dir/BrawlOnline.AppImage"

      if [ ! -e "$app" ]; then
        mkdir -p "$dir"
        notify-send "Brawl Online" "Downloading the launcher..." || true
        curl -fL -o "$app.partial" ${downloadUrl}
        chmod +x "$app.partial"
        mv "$app.partial" "$app"
      fi

      # It picks XWayland by default, which is blurry on scaled monitors
      export GDK_BACKEND="''${GDK_BACKEND:-wayland,x11}"

      # Its Dolphin only runs on X11, which force_zero_scaling below leaves unscaled
      export QT_SCALE_FACTOR="''${QT_SCALE_FACTOR:-1.5}"

      # appimage-run fails from directories its sandbox hides, e.g. /etc/nixos
      cd "$HOME"
      exec appimage-run "$app" "$@"
    '';
  };
in
{
  # The launcher runs its AppImage directly for brawlonline:// links and restarts.
  programs.appimage = {
    enable = true;
    binfmt = true;
  };

  # Polls the GameCube adapter at 1000 Hz instead of 125 Hz
  boot.extraModulePackages = [ config.boot.kernelPackages.gcadapter-oc-kmod ];
  boot.kernelModules = [ "gcadapter_oc" ];

  home-manager.users.jr = {
    home.packages = [ brawlOnline ];

    # Draw X11 windows at full resolution instead of stretching them, for Dolphin.
    # Applies to every X11 app; ones that don't scale themselves look small.
    wayland.windowManager.hyprland.settings.config.xwayland.force_zero_scaling = true;

    xdg.desktopEntries.brawl-online = {
      name = "Brawl Online";
      comment = "Project+ online play with rollback netcode";
      # By name: the DMS launcher caches entries, so a store path goes stale on switch
      exec = "brawl-online %u";
      icon = "applications-games";
      categories = [ "Game" ];
      settings.StartupWMClass = "brawl-online-launcher";
    };
  };
}
