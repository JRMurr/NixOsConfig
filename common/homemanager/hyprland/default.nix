{
  pkgs,
  lib,
  config,
  osConfig,
  ...
}:
let

  inherit (lib.generators) mkLuaInline;

  gcfg = osConfig.myOptions.graphics;
  monitors = gcfg.monitors;

  # ==============================================================================
  # Monitor configuration -> hl.monitor(spec)
  # ==============================================================================
  #
  # Transforms map to Hyprland's integer rotation codes. monitorv2's per-key
  # hyprlang form is gone; hl.monitor takes a single spec table instead.
  rotateToTransform =
    rot:
    if rot == "left" then
      1
    else if rot == "right" then
      3
    else if rot == "inverted" then
      2
    else
      0;

  # Connector names are not stable for docked/hot-plugged outputs: the Dell
  # re-enumerates as DP-3, DP-5, DP-6, ... depending on the port and the boot.
  # Hyprland can match an output by its EDID description instead ("desc:" +
  # what `hyprctl monitors` prints as `description`), which is stable, so prefer
  # that whenever the host set one.
  outputRef = m: if m.description != "" then "desc:${m.description}" else m.name;

  hyprMonitorSpec =
    m:
    let
      pos = m.position or "auto";
      resolution =
        let
          res = m.resolution or "preferred";
          rate = if m ? rate then "@${m.rate}" else "";
        in
        "${res}${rate}";
      transform = if m ? rotate then rotateToTransform m.rotate else 0;
    in
    if m.enable == false then
      {
        output = outputRef m;
        disabled = true;
      }
    else
      {
        output = outputRef m;
        mode = resolution;
        position = pos;
        scale = m.scale or 1;
        inherit transform;
      };

  monitorSpecs = map hyprMonitorSpec monitors;

  # Pin workspaces declared on a monitor to that monitor (was `workspace = N,
  # monitor:X`, now a workspace rule).
  workspacePins = lib.concatMap (
    m:
    lib.optional (m ? workspace) {
      workspace = toString m.workspace;
      monitor = outputRef m;
    }
  ) monitors;

  # ==============================================================================
  # Terminal selection (myOptions.terminal: "kitty" | "ghostty")
  # ==============================================================================
  #
  # The WM launches one terminal for the mod+RETURN bind and one for the
  # scratchpad special workspace. Everything terminal-specific lives in this
  # attrset so swapping the option is the only change needed.
  #
  # `scratchClass` is the window class we spawn the scratchpad with and then
  # match on for the float/size/opacity rule. Note the two terminals differ:
  #   - kitty takes `--class NAME` and accepts any string.
  #   - ghostty takes `--class=NAME` and the value must be a valid GTK
  #     application-ID (g_application_id_is_valid: needs a period, each element
  #     starting with a letter, ...). A bare "ghostty-ws" is silently rejected
  #     and ghostty falls back to "com.mitchellh.ghostty", so the rule wouldn't
  #     match and the window would open full-size instead of the floating box.
  terminals = {
    kitty = {
      launch = "kitty";
      scratchClass = "kitty-ws";
      scratchSpawn = "kitty --class kitty-ws";
    };
    ghostty = {
      launch = "ghostty";
      scratchClass = "com.ghostty.scratchpad";
      scratchSpawn = "ghostty --class=com.ghostty.scratchpad";
    };
  };
  term = terminals.${osConfig.myOptions.terminal};

  # Scratchpads: a special workspace each, toggled by Super + `key`, holding one
  # floating `class` window that `spawn` opens on first use. The terminal one
  # is named independently of which terminal fills it. Rex Rune's app_id is
  # hardcoded upstream (src/app/mod.rs), so it is the class as-is.
  scratchpads = [
    {
      workspace = "term-ws";
      class = term.scratchClass;
      spawn = term.scratchSpawn;
      key = "n";
    }
  ]
  ++ lib.optional osConfig.myOptions.rexRune.enable {
    workspace = "rune-ws";
    class = "dev.shuv.rex-rune";
    spawn = "rex-rune";
    key = "space";
  };

  # https://www.reddit.com/r/hyprland/comments/14pzqi6/is_it_possible_to_limit_only_one_window_client_on/lgh8b2u/
  limitWorkspace = pkgs.writeShellApplication {
    name = "limitWorkspace";

    runtimeInputs = [
      config.wayland.windowManager.hyprland.finalPackage
      pkgs.gawk
      pkgs.socat
    ];

    # lints annoy me...
    checkPhase = "";

    text = ''
      handle() {
        line=$1
        if [[ "$line" = openwindow* ]]; then
          read -r window_address workspace window_class window_title <<<$(echo "$line" | awk -F "[>,]" '{print $3,$4,$5,$6}')
          case "$workspace" in
            ${lib.concatMapStringsSep "\n            " (sp: "special:${sp.workspace}) wanted=${sp.class} ;;") scratchpads}
            *) return ;;
          esac
          if [[ "$window_class" != "$wanted" ]]; then
            # Hyprland 0.55's Lua config makes `hyprctl dispatch` evaluate its
            # argument as Lua (`hl.dispatch(...)`), so the legacy string form
            # `movetoworkspace e+0,address:0x…` is a Lua syntax error and silently
            # does nothing — which is why stray windows were staying in the
            # scratchpad. Use the typed dispatcher: move the window (selected by
            # address) to the current workspace. e+0 = active workspace; move
            # follows the window, matching the old movetoworkspace behaviour.
            hyprctl dispatch "hl.dsp.window.move({ workspace = \"e+0\", window = \"address:0x''${window_address}\" })"
          fi
        fi
      }

      socat -U - UNIX-CONNECT:$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock | while read -r line; do handle "$line"; done
    '';
  };

  # ==============================================================================
  # Notifications follow the focused monitor
  # ==============================================================================
  #
  # wayle's notification daemon can only aim popups at a *single* output
  # (`modules.notifications.popup-monitor` = "primary" or one connector name); it
  # has no built-in "follow focus". But `wayle config set` retargets the running
  # shell live — without touching the read-only home-manager config.toml — so we
  # bridge Hyprland's focus events to it: whenever the focused monitor changes,
  # point popups at it. This handles docked (DP-7) / direct-HDMI (DP-3) /
  # laptop-only transparently, with no connector hardcoded anywhere.
  #
  # Same socket2-listener shape as limitWorkspace above, and launched the same way
  # (a startup exec, so it inherits Hyprland's HYPRLAND_INSTANCE_SIGNATURE env).
  notifyFollowFocus = pkgs.writeShellApplication {
    name = "wayle-notify-follow-focus";

    runtimeInputs = [
      pkgs.socat
      pkgs.jq
      config.services.wayle.package
      config.wayland.windowManager.hyprland.finalPackage
    ];

    # lints annoy me... (matches limitWorkspace)
    checkPhase = "";

    text = ''
      socket="$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock"

      readonly MAX_READY_POLLS=20
      readonly READY_POLL_SECONDS=0.5

      # wayle resolves a connector name only once GDK reports it, which lags
      # behind Hyprland at boot/hotplug. Before that, wayle logs "configured
      # monitor not found, falling back to primary" and pins popups there. Its
      # per-monitor bar layer appearing is the signal that the name resolves.
      wait_known() {
        for _ in $(seq 1 "$MAX_READY_POLLS"); do
          hyprctl layers -j | jq -e --arg ns "wayle-bar-$1" \
            '[.[].levels[][] | select(.namespace == $ns)] | length > 0' >/dev/null && return
          sleep "$READY_POLL_SECONDS"
        done
      }

      # wayle only re-resolves on a value *change*, so setting the stored value
      # again (e.g. runtime.toml kept DP-6 across reboot) leaves a stale fallback
      # in place. Reset first to force a change. `set -e` is on
      # (writeShellApplication): guard so a not-yet-ready wayle can't kill us.
      set_target() {
        wait_known "$1"
        wayle config reset modules.notifications.popup-monitor >/dev/null 2>&1 || true
        wayle config set modules.notifications.popup-monitor "$1" >/dev/null 2>&1 || true
      }

      # socket2 only emits *changes*, so seed from the currently-focused monitor.
      current=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')
      [ -n "$current" ] && set_target "$current"

      # focusedmon>>MONITORNAME,WORKSPACENAME on every monitor focus change.
      socat -U - UNIX-CONNECT:"$socket" | while read -r line; do
        case "$line" in
          "focusedmon>>"*)
            mon=''${line#focusedmon>>}
            mon=''${mon%%,*}
            set_target "$mon"
            ;;
        esac
      done
    '';
  };

  # Things to run once on session start. Was `exec-once`; the Lua API listens on
  # the `hyprland.start` event instead (see extraConfig below).
  startupExecs = [
    "hyprctl setcursor Adwaita 24"
    # Runs on the hyprland.start event (session start), not on `hyprctl reload`,
    # so a rebuild+reload won't relaunch it — the original instance keeps running.
    "${lib.getExe limitWorkspace}"
    # "noctalia-shell"
  ]
  # Notifications follow the focused monitor (see notifyFollowFocus above). DMS
  # has a setting for that.
  ++ lib.optional config.services.wayle.enable "${lib.getExe notifyFollowFocus}";

in

{
  imports = lib.optionals (gcfg.enable) [
    # ./waybar.nix
    # ./wayle.nix
    ./dms.nix
    # ./hyprlock.nix
    ./swaylock.nix
  ];
  config = lib.mkIf gcfg.enable {

    # Catppuccin's hyprland module installs ~/.config/hypr/themes/catppuccin.lua
    # and injects `local colors = require('themes.catppuccin')` into our config.
    # We reference that `colors` table for borders/groupbar below instead of
    # hardcoding hex, so colours track the configured flavor/accent.
    catppuccin.hyprland.enable = true;

    home.packages = with pkgs; [
      nwg-look
    ];

    gtk.cursorTheme = {
      # package = pkgs.comixcursors.Opaque_Black;
      name = "Adwaita";
    };

    # wayle's home-manager module wires its own systemd unit, but bound to
    # graphical-session.target (it's compositor-agnostic), which races the
    # WAYLAND_DISPLAY export at login. Its start-ordering override — the wayle
    # equivalent of the old hyprpanel one — lives in wayle.nix, next to the service.

    wayland.windowManager.hyprland.enable = true;

    # Hyprland 0.55+ deprecates hyprlang in favour of Lua. home-manager renders
    # `settings` as `hl.*()` calls into ~/.config/hypr/hyprland.lua under this
    # mode. (Default would be "hyprlang" only because our home.stateVersion is
    # ancient; set explicitly.)
    wayland.windowManager.hyprland.configType = "lua";

    wayland.windowManager.hyprland.settings = lib.mkMerge [
      (import ./binds.nix {
        inherit
          pkgs
          lib
          config
          osConfig
          term
          scratchpads
          ;
      })

      # Monitors + workspace->monitor pins
      {
        monitor = monitorSpecs;
        workspace_rule = workspacePins;
      }

      # float windows that make sense
      {
        # `hyprctl clients` to inspect open windows. Each rule is one
        # hl.window_rule({ match = {...props}, ...effects }).
        window_rule = [
          {
            match.class = "org\\.pulseaudio\\.pavucontrol";
            float = true;
            size = [
              1100
              1100
            ];
            center = true;
          }
          # file picker dialogs
          {
            match.title = "(Open File)";
            float = true;
          }
        ];
      }

      # scratchpad workspaces (terminal per myOptions.terminal, Rex Rune).
      # The window is spawned by a `workspace.created` handler in extraConfig.
      {
        # Make it a floating 90% x 90% slightly transparent window *on that
        # special workspace*. size/move take vec2 tables; opacity is a string
        # multiplier.
        window_rule = map (sp: {
          match = {
            class = "^${sp.class}$";
            workspace = "special:${sp.workspace}";
          };
          float = true;
          center = true;
          size = [
            "(monitor_w*0.9)"
            "(monitor_h*0.9)"
          ];
          opacity = "0.95";
        }) scratchpads;
      }

      #####################
      ### LOOK AND FEEL ###
      #####################
      #
      # All the old `general {}` / `decoration {}` / etc. blocks collapse into a
      # single hl.config({ ... }) table. Refer to
      # https://wiki.hypr.land/Configuring/Basics/Variables/
      {
        config = {
          general = {
            gaps_in = 5;
            gaps_out = 10;

            border_size = 1;

            # Reference the catppuccin `colors` lua local (see
            # ~/.config/hypr/themes/catppuccin.lua). gradient = a color, or
            # { colors = {...}, angle = N }; accent tracks catppuccin.accent.
            "col.active_border" = mkLuaInline "{ colors = { colors.accent, colors.rosewater }, angle = 45 }";
            "col.inactive_border" = mkLuaInline "colors.surface0";

            resize_on_border = false;
            allow_tearing = false;

            layout = "dwindle";
          };

          decoration = {
            rounding = 10;
            rounding_power = 4;

            active_opacity = 1.0;
            inactive_opacity = 1.0;

            shadow = {
              enabled = true;
              range = 4;
              render_power = 3;
              color = "rgba(1a1a1aee)";
            };

            blur = {
              enabled = true;
              size = 8;
              passes = 3;
              new_optimizations = true;
              noise = 0.02;
              contrast = 0.9;
              brightness = 0.8;
              vibrancy = 0.1696;
            };
          };

          # Styled as a second row of the DMS bar (./dms.nix).
          group.groupbar = {
            gradients = true;
            height = 24;
            indicator_height = 0;

            # Gaps and rounded corners show the wallpaper. Between tabs that is the
            # separator: Hyprland can't draw one.
            gaps_in = 3;
            gaps_out = 0;
            gradient_rounding = 0;

            font_family = "Google Sans Flex"; # DMS's default; installed by common/fonts.nix
            font_size = 12;
            text_padding = 12;

            "col.active" = mkLuaInline "colors.surface0";
            "col.inactive" = mkLuaInline "colors.base";
            text_color = mkLuaInline "colors.accent";
            text_color_inactive = mkLuaInline "colors.subtext0";
          };

          animations.enabled = true;

          # was the `dwindle {}` / `master {}` / `input {}` / `misc {}` blocks in
          # extraConfig
          dwindle.preserve_split = true; # You probably want this
          master.new_status = "master";

          input = {
            kb_layout = "us";
            follow_mouse = 1;
            sensitivity = 0; # -1.0 - 1.0, 0 means no modification.
            touchpad.natural_scroll = false;
          };

          misc = {
            force_default_wallpaper = 0; # disable the anime mascot wallpapers
            disable_hyprland_logo = true;
            disable_splash_rendering = true; # hide the random quote/splash text
            # Safety net: if anything DPMS's the panel off, input turns it back on.
            key_press_enables_dpms = true;
            mouse_move_enables_dpms = true;
          };

          # Chromium/Electron tag their color space, so auto HDR switched the
          # monitor mode on every fullscreen toggle: a full modeset that
          # blanked the screen for ~1s (NVIDIA + 4K).
          render.cm_auto_hdr = 0;
        };

        # Beziers (was `bezier = name, x0,y0,x1,y1`) -> hl.curve(name, { points })
        curve = [
          {
            _args = [
              "easeOut" # smooth decel, no overshoot
              {
                type = "bezier";
                points = [
                  [
                    0.25
                    1
                  ]
                  [
                    0.5
                    1
                  ]
                ];
              }
            ];
          }
          {
            _args = [
              "liner"
              {
                type = "bezier";
                points = [
                  [
                    1
                    1
                  ]
                  [
                    1
                    1
                  ]
                ];
              }
            ];
          }
        ];

        # Animations (was `animation = name, onoff, speed, curve[, style]`)
        animation = [
          {
            leaf = "windows";
            enabled = true;
            speed = 3;
            bezier = "easeOut";
          }
          {
            leaf = "windowsIn";
            enabled = true;
            speed = 3;
            bezier = "easeOut";
            style = "popin 90%";
          }
          {
            leaf = "windowsOut";
            enabled = true;
            speed = 2;
            bezier = "easeOut";
            style = "popin 90%";
          }
          {
            leaf = "windowsMove";
            enabled = true;
            speed = 3;
            bezier = "easeOut";
          }
          {
            leaf = "border";
            enabled = true;
            speed = 1;
            bezier = "liner";
          }
          {
            leaf = "borderangle";
            enabled = true;
            speed = 30;
            bezier = "liner";
            style = "loop";
          }
          {
            leaf = "fade";
            enabled = true;
            speed = 3;
            bezier = "easeOut";
          }
          {
            leaf = "workspaces";
            enabled = true;
            speed = 3;
            bezier = "easeOut";
          }
          {
            leaf = "specialWorkspace";
            enabled = true;
            speed = 3;
            bezier = "easeOut";
            style = "fade";
          }
          {
            leaf = "zoomFactor";
            enabled = true;
            speed = 3;
            bezier = "easeOut";
          }
        ];

        # Environment variables (was `env = KEY,VALUE`)
        env = [
          {
            _args = [
              "XCURSOR_SIZE"
              "24"
            ];
          }
          {
            _args = [
              "HYPRCURSOR_SIZE"
              "24"
            ];
          }
        ];

        # Per-device input (was `device { name = ...; sensitivity = ...; }`)
        device = [
          {
            name = "epic-mouse-v1";
            sensitivity = -0.5;
          }
        ];
      }

      # https://wiki.hypr.land/Configuring/Workspace-Rules/#smart-gaps-ignoring-special-workspaces
      {
        workspace_rule = [
          {
            workspace = "w[tv1]s[false]";
            gaps_out = 0;
            gaps_in = 0;
          }
          {
            workspace = "f[1]s[false]";
            gaps_out = 0;
            gaps_in = 0;
          }
        ];
        window_rule = [
          {
            match = {
              float = false;
              workspace = "w[tv1]s[false]";
            };
            border_size = 0;
            rounding = 0;
          }
          {
            match = {
              float = false;
              workspace = "f[1]s[false]";
            };
            border_size = 0;
            rounding = 0;
          }

          # Ignore maximize requests from apps.
          {
            match.class = ".*";
            suppress_event = "maximize";
          }
          # Fix some dragging issues with XWayland
          {
            match = {
              class = "^$";
              title = "^$";
              xwayland = true;
              float = true;
              fullscreen = false;
              pin = false;
            };
            no_focus = true;
          }
        ];
      }
    ];

    # Autostart: the Lua API runs things on the `hyprland.start` event rather than
    # `exec-once`. extraConfig is appended verbatim to hyprland.lua, so this is
    # raw Lua.
    wayland.windowManager.hyprland.extraConfig = ''
      hl.on("hyprland.start", function()
      ${lib.concatMapStringsSep "\n" (c: ''  hl.exec_cmd("${c}")'') startupExecs}
      end)

      -- Spawn a scratchpad's window when its special workspace is first
      -- created. A --class there is the Wayland app_id the window rule matches on.
      local scratchpads = {
      ${lib.concatMapStringsSep "\n" (sp: ''  ["special:${sp.workspace}"] = "${sp.spawn}",'') scratchpads}
      }
      hl.on("workspace.created", function(ws)
        local spawn = scratchpads[ws.name]
        if spawn == nil or not ws.is_empty then
          return
        end

        hl.exec_cmd(spawn, { workspace = ws.name })
      end)
    '';
  };
}
