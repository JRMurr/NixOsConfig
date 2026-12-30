# DankMaterialShell (being renamed dux-shell), on trial in place of wayle.nix.
#
# To switch back, import ./wayle.nix instead of this file in ./default.nix. Never
# import both: they compete for org.freedesktop.Notifications. DMS also draws the
# wallpaper, so wayle would need hyprpaper back.
#
# The generated files are read-only, so changes made in DMS's settings UI last
# only until it restarts. Setting names and defaults, at the pinned version:
# quickshell/Common/settings/{SettingsSpec,SessionSpec,BarWidgetDefaults}.js and
# DCommon/Common/settings/Shared*Spec.js.
{
  pkgs,
  lib,
  config,
  osConfig,
  inputs,
  ...
}:
let
  gcfg = osConfig.myOptions.graphics;
  isLaptop = osConfig.myOptions.laptop;
  rextile = osConfig.myOptions.rextile.enable;
  rextilePlugin = "${config.services.rextile.package}/share/rextile/dms";
  screenRecorderPlugin = pkgs.fetchFromGitHub {
    owner = "arqueon";
    repo = "dms-screen-recorder";
    rev = "2778a261045b317df3f8b0f133ddea039e9d714a"; # 1.5.5
    hash = "sha256-kbTPLrmcrRlu+kz/sfxSWbHGWmpBVLf0vJwF/yREDfo=";
  };
  # The plugin only records mp4. Adds a webm next to it, at most 1080 high.
  toWebm = pkgs.writeShellApplication {
    name = "recording-to-webm";
    runtimeInputs = [ pkgs.ffmpeg ];
    text = ''
      out="''${1%.mp4}.webm"

      if nice -n 19 ffmpeg -nostdin -v error -y -i "$1" -vf "scale=-2:'min(1080,ih)'" \
        -c:v libvpx-vp9 -crf 30 -b:v 0 -row-mt 1 -cpu-used 4 -threads 8 -c:a libopus "$out"; then
        dms notify "Screen Recorder" "Saved $out"
        exit
      fi

      rm -f "$out"
      dms notify -u critical "Screen Recorder" "webm conversion failed; kept $1"
    '';
  };
  # Rex's program icons, by way of rex-rune. As PNG: Qt doesn't draw these SVGs' masks.
  programIcons = pkgs.runCommand "rex-program-icons" { nativeBuildInputs = [ pkgs.resvg ]; } ''
    mkdir $out
    for tile in ${inputs.rex-rune}/resources/program-icons/tiles/*.svg; do
      resvg --width 128 --height 128 "$tile" "$out/$(basename "$tile" .svg).png"
    done
  '';

  # ==============================================================================
  # Bars
  # ==============================================================================

  # EDID models that always get the main bar. The Dell moves between hosts, and
  # its connector name changes between docks.
  mainBarModels = [ "AW3225QF" ];

  isMain = m: m.primary || m.mainBar;
  barMonitors = lib.partition isMain (lib.filter (m: m.enable) gcfg.monitors);
  simpleScreens = map (m: m.name) barMonitors.wrong;

  # A bare string matches a connector name or an EDID model.
  mainScreens = map (m: m.name) barMonitors.right ++ mainBarModels;

  wallpaperDir = "${config.home.homeDirectory}/Pictures/Wallpapers";
  wallpaperMonitors = lib.filter (m: m.wallpaper != null) gcfg.monitors;
  wallpaperPaths = map (m: "${wallpaperDir}/${m.wallpaper}") wallpaperMonitors;

  # The hosts' default wallpapers (`monitors.*.wallpaper`), linked into wallpaperDir.
  defaultWallpapers = [
    (pkgs.fetchurl {
      url = "https://w.wallhaven.cc/full/85/wallhaven-85yl61.png";
      hash = "sha256-tCkEbWaWcQWk5DkYM5jMKTz1uYb+tIzt76KTVEysKpM=";
    })
    (pkgs.fetchurl {
      url = "https://w.wallhaven.cc/full/d8/wallhaven-d8p8zg.jpg";
      hash = "sha256-at9yx0J/GNrNRbTYe4L+NeDjSDJt5FbaDc6HK1ol6GQ=";
    })
  ];

  powerMenu = {
    id = "powerMenuButton";
  };

  workspaces = {
    id = "workspaceSwitcher";
    showWorkspaceIndex = true;
  };

  media = {
    id = "music";
    # Lyrics come from third-party sites, looked up per track.
    mediaShowLyrics = false;
  };

  # One button, one popout: DMS has no separate volume, network and bluetooth
  # widgets.
  controlCenter = {
    id = "controlCenterButton";
    showAudioPercent = true;
  };

  volumeOnly = controlCenter // {
    showNetworkIcon = false;
    showBluetoothIcon = false;
    showVpnIcon = false;
  };

  clock = {
    id = "clock";
    clockDateOrder = "dateFirst";
  };

  mkBar =
    bar:
    {
      enabled = true;
      position = 0; # top
      # 34px and flush with the screen edge, as wayle's bar at scale 0.75.
      innerPadding = -2;
      spacing = 0;
      hoverPopouts = true;

      # No bar background: each widget is a rounded pill over the wallpaper.
      followInterfaceStyle = false; # or `transparency` is ignored
      transparency = 0;
      widgetStyle = "pills";
      widgetPadding = 7;
      maximizeWidgetIcons = true;
      maximizeWidgetText = true;

      centerWidgets = [ media ];
    }
    // bar;

  mainBar = mkBar {
    id = "main";
    name = "Main";
    screenPreferences = mainScreens;
    # An undeclared monitor used on its own (lid closed). Off where a simple bar
    # exists: that screen would then get both.
    showOnLastDisplay = simpleScreens == [ ];
    leftWidgets = [
      powerMenu
      workspaces
    ]
    # Rex sessions and tabs: the plugin below. Before the window title, whose width varies.
    ++ lib.optional rextile { id = "rextile"; }
    ++ [ { id = "focusedWindow"; } ];
    rightWidgets = [
      { id = "screenRecorder"; }
      controlCenter
    ]
    ++ lib.optional isLaptop { id = "battery"; }
    ++ [
      { id = "systemTray"; }
      clock
      { id = "notificationButton"; }
    ];
  };

  simpleBar = mkBar {
    id = "simple";
    name = "Simple";
    screenPreferences = simpleScreens;
    leftWidgets = [
      powerMenu
      workspaces
    ];
    rightWidgets = [
      volumeOnly
      { id = "systemTray"; }
      { id = "notificationButton"; }
    ];
  };

  # ==============================================================================
  # Theme (Catppuccin Mocha, mauve accent)
  # ==============================================================================

  # Same roles as wayle's palette: bars on base, cards on surface0, raised on
  # surface1.
  mochaTheme = (pkgs.formats.json { }).generate "catppuccin-mocha-mauve.json" {
    name = "Catppuccin Mocha";
    dark = {
      primary = "#cba6f7"; # mauve
      primaryText = "#11111b"; # crust
      secondary = "#89b4fa"; # blue
      surface = "#1e1e2e"; # base
      surfaceText = "#cdd6f4"; # text
      surfaceVariant = "#45475a"; # surface1
      surfaceVariantText = "#a6adc8"; # subtext0
      surfaceTint = "#cba6f7"; # mauve
      background = "#1e1e2e"; # base
      backgroundText = "#cdd6f4"; # text
      outline = "#6c7086"; # overlay0
      surfaceContainerLowest = "#181825"; # mantle
      surfaceContainer = "#313244"; # surface0
      surfaceContainerHigh = "#45475a"; # surface1
      surfaceContainerHighest = "#585b70"; # surface2
      error = "#f38ba8"; # red
      warning = "#f9e2af"; # yellow
      success = "#a6e3a1"; # green
      info = "#89b4fa"; # blue
    };
  };
in
{
  programs.dank-material-shell = {
    enable = true;
    package = pkgs.dux-shell;

    systemd = {
      enable = true;
      # Not graphical-session.target: see the start-ordering note in wayle.nix.
      target = "hyprland-session.target";
    };

    # Without matugen DMS cannot write themes for other apps.
    enableDynamicTheming = false;
    enableCalendarEvents = false; # khal, which isn't set up here

    plugins = {
      rextile = lib.mkIf rextile {
        src = rextilePlugin;
        settings.icons = "${programIcons}";
      };

      screenRecorder = {
        src = screenRecorderPlugin;
        settings = {
          captureSource = "portal"; # pick a screen, window or area each time
          audioMode = "none";
          postRecordCommand = ''${lib.getExe toWebm} "$1"'';
        };
      };
    };
    # Writes the file that enables them; off by default when none has settings.
    managePluginSettings = true;

    settings = {
      configVersion = 42; # lets a newer DMS migrate these

      barConfigs = [ mainBar ] ++ lib.optional (simpleScreens != [ ]) simpleBar;
      barElevationEnabled = false; # the transparent bar would still cast a shadow
      density = "compact";

      currentThemeName = "custom";
      currentThemeCategory = "custom";
      customThemeFile = "${mochaTheme}";
      runDmsMatugenTemplates = false;
      syncModeWithPortal = false;

      clockFormat = "12h";
      clockDateFormat = "dddd, MMMM d, yyyy";
      padHours12Hour = true;
      useFahrenheit = true;

      notificationFocusedMonitor = true;
      soundsEnabled = false;

      # mpris-proxy players carry the headset's name, and DMS can't match on the
      # bus name. TODO: add each headset that shows up in the media widget.
      mediaExcludePlayers = [ "HDB 630" ];

      # hypridle and swaylock own idle and locking; DMS's own idle timeouts
      # default to off. Its lock button goes through logind to swaylock.
      loginctlLockIntegration = false;
      fadeToLockEnabled = false;
      fadeToDpmsEnabled = false;
      customPowerActionLock = "loginctl lock-session";
    };

    session = {
      configVersion = 7;
      weatherLocation = "Washington, DC";
      weatherCoordinates = "38.91,-77.04";
      pinnedPlayerIdentity = "Aeri"; # ytm-rs

      # Undeclared monitors get the first wallpaper.
      wallpaperPath = if wallpaperPaths == [ ] then "" else lib.head wallpaperPaths;
      perMonitorWallpaper = true;
      monitorWallpapers = lib.listToAttrs (
        lib.zipListsWith (m: path: lib.nameValuePair m.name path) wallpaperMonitors wallpaperPaths
      );
      monitorCyclingSettings = lib.genAttrs (map (m: m.name) gcfg.monitors) (_: {
        random = true; # for the next-wallpaper bind; no timed cycling
      });

      wallpaperFolders = [
        {
          path = wallpaperDir;
          recursive = true;
        }
      ];
      wallpaperHideMismatched = true; # portrait images on portrait monitors
    };

    # On by default, and it saves everything copied to disk.
    clipboardSettings.disabled = true;
  };

  # Without a theme Qt only searches hicolor, which lacks generic icons such as
  # udiskie's drive-removable-media; the tray then shows a checkerboard. DMS's own
  # icon theme setting would also rewrite GTK's and Qt's.
  systemd.user.services.dms.Service.Environment = [ "QS_ICON_THEME=Adwaita" ];

  # A running DMS doesn't pick up new settings or plugins.
  systemd.user.services.dms.Unit.X-Restart-Triggers = [
    config.xdg.configFile."dms/settings.json".source
    config.xdg.stateFile."dms/session.json".source
    screenRecorderPlugin
  ]
  ++ lib.optional rextile rextilePlugin;

  home.file = lib.listToAttrs (
    map (image: lib.nameValuePair "${wallpaperDir}/${image.name}" { source = image; }) defaultWallpapers
  );

  home.packages = [
    pkgs.gpu-screen-recorder # the screenRecorder plugin runs it from PATH

    # Without its portal backend, which would take over every app's file dialogs.
    # Its FileManager1 service stays: it takes "show in folder" from Thunar.
    (pkgs.symlinkJoin {
      name = "dux-files-app";
      paths = [ pkgs.dux-files ];
      postBuild = "rm -r $out/share/xdg-desktop-portal $out/share/dbus-1/services/*portal*";
    })
  ];

  # A switch swaps the profile's symlink, which DMS doesn't notice, so its launcher
  # keeps the old apps. A change in a real directory it watches makes it rescan.
  home.activation.rescanApps = lib.hm.dag.entryAfter [ "installPackages" "linkGeneration" ] ''
    appsDir="${config.xdg.dataHome}/applications"
    run mkdir -p "$appsDir"
    run touch "$appsDir/.rescan"
    run rm -f "$appsDir/.rescan"
  '';

  # Desktop-specific, since apps write to mimeapps.list themselves.
  xdg.configFile."hyprland-mimeapps.list".source =
    (pkgs.formats.ini { }).generate "hyprland-mimeapps.list"
      {
        "Default Applications" = {
          "inode/directory" = "dev.duxlabs.files.desktop";
          "x-scheme-handler/trash" = "dev.duxlabs.files.desktop";
        };
      };

  # Without dynamic theming DMS publishes no colors, and dfiles falls back to a
  # light preset. Read-only, so settings changed in its UI don't persist.
  xdg.configFile."dfiles/ui-settings.json".source =
    (pkgs.formats.json { }).generate "dfiles-ui-settings.json"
      {
        themeMode = "dark";
        colorSource = "custom";
        customThemeFile = "${mochaTheme}";
      };
}
