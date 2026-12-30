# Hyprland keybinds: a `settings` fragment merged in by ./default.nix.
{
  pkgs,
  lib,
  config,
  osConfig,
  # Picked in ./default.nix, whose window rules need them too.
  term,
  scratchpads,
}:
let

  inherit (lib.generators) mkLuaInline;

  # Original i3 config used Mod4; Hyprland calls that "SUPER"
  modifier = "SUPER";

  # ==============================================================================
  # Lua dispatcher / bind helpers
  # ==============================================================================
  #
  # Since Hyprland 0.55 the config is Lua: each bind is an `hl.bind(keys,
  # dispatcher, opts?)` call rather than a `bind = mod, key, dispatcher, args`
  # string. home-manager's lua renderer turns a `settings.bind` list entry of the
  # form `{ _args = [ keys dispatcher opts ]; }` into exactly that call, running
  # each arg through its Lua generator. A `mkLuaInline` value is emitted verbatim
  # (so it becomes a real `hl.dsp.*()` call, not a quoted string); plain strings
  # are quoted; attrsets become Lua tables.
  #
  # binds/superBinds take the flags for a group, then `keys = dispatcher` pairs, so
  # call sites read like the wiki examples. Pairs come out sorted by key: binds on
  # the same key whose order matters go in separate groups.

  binds =
    flags:
    lib.mapAttrsToList (
      keys: dispatcher: {
        _args = [
          keys
          (mkLuaInline dispatcher)
        ]
        ++ lib.optional (flags != { }) flags;
      }
    );
  superBinds =
    flags: group: binds flags (lib.mapAttrs' (keys: lib.nameValuePair "${modifier} + ${keys}") group);

  # Common dispatchers as small builders to avoid hand-escaping quotes.
  exec = cmd: ''hl.dsp.exec_cmd("${cmd}")'';
  focusDir = d: ''hl.dsp.focus({ direction = "${d}" })'';
  moveDir = d: ''hl.dsp.window.move({ direction = "${d}", group_aware = true })'';
  # rextile: in a Rex tab (each Rex block a window), a bind acts on Rex instead.
  # `rex` is a Lua local loading rextile's share/rextile/binds.lua.
  rextile = osConfig.myOptions.rextile.enable;
  rexOr = rexAction: other: if rextile then "rex.either(${rexAction}, ${other})" else other;

  # rofi.nix is off while DMS is on.
  menus =
    if config.programs.dank-material-shell.enable then
      {
        launcher = "dms ipc call launcher toggle";
        power = "dms ipc call powermenu toggle";
      }
    else
      {
        launcher = "rofi -show run";
        power = "rofi -show p -modi p:rofi-power-menu";
      };

  focusWs = n: "hl.dsp.focus({ workspace = ${toString n} })";
  moveToWs = n: "hl.dsp.window.move({ workspace = ${toString n} })";

  # Pastes a monospaced pleading emoji into the focused window. Unicode emoji,
  # not Zulip `:shortcodes:`, since a code block doesn't render shortcodes.
  # Pasted rather than typed: wtype keystrokes truncate codepoints above
  # U+FFFF (🥺 arrives as 梁).
  # The sleep gives the user time to let go of the bind's modifiers: keys
  # sent while Super is held trigger other Hyprland binds.
  # TODO: restore the previous clipboard contents.
  pleadingMacro = pkgs.writeShellApplication {
    name = "pleading-macro";

    runtimeInputs = [
      pkgs.wtype
      pkgs.wl-clipboard
    ];

    text = ''
      MODIFIER_RELEASE_SECONDS=0.4

      wl-copy <<'EOF'
      ```
       🥺
      👉👈
      ```
      EOF

      sleep "$MODIFIER_RELEASE_SECONDS"
      wtype -M ctrl -k v -m ctrl
    '';
  };

  # DMS picks at random from the wallpapers that fit the monitor.
  nextWallpaper = pkgs.writeShellApplication {
    name = "next-wallpaper";

    runtimeInputs = [
      pkgs.jq
      config.wayland.windowManager.hyprland.finalPackage
    ];

    text = ''
      FOCUSED_MONITOR=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')

      dms ipc call wallpaper nextFor "$FOCUSED_MONITOR"
    '';
  };

in
lib.optionalAttrs rextile {
  rex._var = mkLuaInline ''dofile("${config.services.rextile.package}/share/rextile/binds.lua")'';
}
// {
  bind =
    superBinds { } {
      "P" = "hl.dsp.window.pseudo()"; # dwindle pseudo-tile

      # Move focus with mainMod + arrows
      "left" = focusDir "l";
      "right" = focusDir "r";
      "up" = focusDir "u";
      "down" = focusDir "d";

      # tabbed groups https://wiki.hypr.land/Configuring/Dispatchers/#grouped-tabbed-windows
      "w" = "hl.dsp.group.toggle()";
      "SHIFT + left" = rexOr ''rex.move("l")'' (moveDir "l");
      "SHIFT + right" = rexOr ''rex.move("r")'' (moveDir "r");
      "SHIFT + up" = rexOr ''rex.move("u")'' (moveDir "u");
      "SHIFT + down" = rexOr ''rex.move("d")'' (moveDir "d");

      "RETURN" = rexOr ''rex.split("right")'' (exec term.launch); # terminal
      "D" = exec menus.launcher; # launcher
      "SHIFT + Q" = rexOr "rex.close()" "hl.dsp.window.close()"; # kill
      "SHIFT + C" = rexOr "rex.copy_mode()" (exec "hyprctl reload"); # select and copy by keyboard, or reload config
      "SHIFT + R" = exec "hyprctl reload"; # i3 "restart"
      "SHIFT + E" = exec menus.power; # exit menu
      "SHIFT + ESCAPE" = exec menus.power; # power menu
      "F" = "hl.dsp.window.fullscreen()"; # toggle fullscreen
      "Z" = rexOr "rex.zoom()" ''hl.dsp.window.fullscreen({ mode = "maximized" })''; # toggle zoom
      "SHIFT + SPACE" = rexOr "rex.float()" "hl.dsp.window.float()"; # toggle float
      "CTRL + M" = exec "pavucontrol";
      "F2" = exec "firefox";
      "CTRL + L" = exec "loginctl lock-session";
      "SHIFT + w" = exec (lib.getExe nextWallpaper);
    }
    ++ lib.optionals config.programs.dank-material-shell.enable (
      superBinds { } {
        "Tab" = exec "dms ipc call hypr toggleOverview"; # workspace overview
      }
    )
    # On release, so held mod keys don't mix with the typed text.
    ++ superBinds { release = true; } {
      "SHIFT + P" = exec (lib.getExe pleadingMacro);
    }
    # scratchpad workspaces
    ++ lib.concatMap (
      sp: superBinds { } { ${sp.key} = ''hl.dsp.workspace.toggle_special("${sp.workspace}")''; }
    ) scratchpads
    # Workspaces 1-10 (key "0" -> workspace 10): focus, or move the focused window there
    ++ lib.concatMap (
      n:
      let
        key = toString (lib.mod n 10);
      in
      superBinds { } {
        ${key} = focusWs n;
        "SHIFT + ${key}" = moveToWs n;
      }
    ) (lib.range 1 10)
    # Mouse: drag to move / resize (was bindm)
    ++ superBinds { mouse = true; } {
      "mouse:272" = "hl.dsp.window.drag()";
      "mouse:273" = "hl.dsp.window.resize()";
    }
    # rextile: a shell below, the launcher's Rex mode, tab toggle and session list, and
    # dragging Rex's split borders (in a Rex tab, Hyprland's resize only resizes floating
    # panes). drag_end also tells Rex where a floating pane was left.
    ++ lib.optionals rextile (
      superBinds { } {
        "SHIFT + RETURN" = ''rex.either(rex.split("down"), ${exec term.launch})'';
        "R" = exec "dms ipc call spotlight openQuery 'rx '";
        # The list, to pick from, when the last tab is gone.
        "grave" = exec "rextile toggle || dms ipc call widget toggle rextile";
        "B" = exec "dms ipc call widget toggle rextile";
        # A pane moved off its tab goes back to it; the pane closed last comes back.
        "SHIFT + B" = "rex.back()";
        "SHIFT + Z" = "rex.undo_close()";
        # Another program's window: pick a tab to put it in, or take it out of one.
        "T" = exec "dms ipc call spotlight openQuery 'rx send '";
        # Only a floating pane minimizes; restore brings back the last one.
        "M" = "rex.minimize()";
        "SHIFT + M" = "rex.restore()";
        # Leader: the next keys do what Rex's config binds them to with rex.bind.
        "A" = "rex.rex_key()";
        "mouse:273" = "rex.drag_start";
      }
      ++ superBinds { release = true; } {
        "mouse:272" = "rex.drag_end";
        "mouse:273" = "rex.drag_end";
      }
    )
    # Volume / mic / brightness (was bindel: repeat + works while locked)
    ++
      binds
        {
          repeating = true;
          locked = true;
        }
        {
          XF86AudioRaiseVolume = exec "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+";
          XF86AudioLowerVolume = exec "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-";
          XF86AudioMute = exec "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
          XF86AudioMicMute = exec "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle";
          XF86MonBrightnessUp = exec "brightnessctl -e4 -n2 set 5%+";
          XF86MonBrightnessDown = exec "brightnessctl -e4 -n2 set 5%-";
        }
    # Screenshot + media (was bindl: works while locked)
    ++ superBinds { locked = true; } {
      "SHIFT + s" = exec "${lib.getExe pkgs.hyprshot} -m region";
    }
    ++ binds { locked = true; } {
      XF86AudioNext = exec "playerctl next";
      XF86AudioPause = exec "playerctl play-pause";
      XF86AudioPlay = exec "playerctl play-pause";
      XF86AudioPrev = exec "playerctl previous";
    };
}
