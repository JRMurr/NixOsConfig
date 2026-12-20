{
  pkgs,
  lib,
  config,
  ...
}:
let
  skills = config.myOptions.llm.skills;
  rexEnabled = builtins.elem "rex" skills;

  lificUrl = "https://lific.jrnet.win";

  # What `rex skill setup` writes: a stub that defers to the installed CLI,
  # so the guide tracks the Rex version.
  rexSkill = pkgs.writeTextDir "SKILL.md" ''
    ---
    name: rex
    description: Use the rex CLI to manage Rex sessions, open tabs, arrange panes, run commands, inspect terminal output, and control connected Rex apps.
    metadata:
      rex-stub: "2"
    ---
    <!-- Managed by home-manager (common/homemanager/llms/claude). -->

    Run `rex __internal skill --feature-session-naming=false` and follow the guide it prints. The guide comes from
    the installed Rex CLI, so it describes the commands available in that version.

    If the command fails, the installed Rex version predates the guide. Start with
    `rex whoami --json`, then use `rex --help` and `rex COMMAND --help`.
  '';

  # Tells the agent which Rex session/terminal it is in. Silent outside Rex.
  rexHook = {
    hooks = [
      {
        type = "command";
        command = "${pkgs.rex}/bin/rex __internal session-start --agent claude --feature-session-naming=false 2>/dev/null || true";
        timeout = 5;
      }
    ];
  };

  # Rex sets only REX_BLOCK, and takes a block ID wherever a session goes.
  # TODO: upstream to agavra/tuicr.
  tuicrSkill = pkgs.runCommand "tuicr-skill" { } ''
    cp -r ${pkgs.tuicr.src}/skills/tuicr $out
    chmod -R u+w $out
    substituteInPlace $out/tuicr-wrapper-rex.sh \
      --replace-fail '[[ -n "''${REX_SESSION:-}" && -n "''${REX_BLOCK:-}" ]]' '[[ -n "''${REX_BLOCK:-}" ]]' \
      --replace-fail '-s "$REX_SESSION"' '-s "''${REX_SESSION:-$REX_BLOCK}"'
    substituteInPlace $out/SKILL.md \
      --replace-fail '`$REX_SESSION` and `$REX_BLOCK` are set' '`$REX_BLOCK` is set' \
      --replace-fail 'when a user needs an interactive review pane.' 'only when the user asks to see the diff or review it.' \
      --replace-fail 'When the user needs an interactive tuicr pane and no active session exists:' 'Open a pane only when the user asks to see the diff or review it; never on your own initiative. If they asked and no active session exists:' \
      --replace-fail '| Start a new tuicr pane with the matching wrapper |' '| If the user asked for the diff, start a new tuicr pane with the matching wrapper |'
  '';

  skillSources = {
    agent-browser = "${pkgs.llm-agents.agent-browser.src}/skills/agent-browser";
    hegel = "${pkgs.hegel-skill}/skills/hegel";
    i-have-adhd = "${pkgs.i-have-adhd-skill}/skills/i-have-adhd";
    rex = "${rexSkill}";
    rex-show = "${pkgs.rex-show}/share/rex-show/skill";
    # Its wrappers need tuicr (common/homemanager/tuicr.nix), rex and jq.
    tuicr = "${tuicrSkill}";
  };

  skillFiles = lib.mapAttrs' (name: source: {
    name = ".claude/skills/${name}";
    value = {
      inherit source;
      recursive = true;
    };
  }) (lib.getAttrs skills skillSources);
in
{
  programs.claude-code = {
    enable = true;
    package = pkgs.llm-agents.claude-code;
    skills = { };

    # settings.json stays writable; declared keys are merged in on each switch
    # and win over in-app edits. Arrays are replaced, so SessionStart hooks
    # belong here, not in the file. Everything else is Claude's to manage.
    mutableSettings = true;
    settings.hooks.SessionStart = lib.optional rexEnabled rexHook;
    # Empty, not absent: the merge never deletes keys, so this clears the old tuicr hook.
    settings.hooks.PostToolUse = [ ];

    mcpServers = {
      # nixos = {
      #   command = "${pkgs.mcp-nixos}/bin/mcp-nixos";
      # };
      # Issue tracker on thicc-server (hosts/thicc-server/lific.nix). A local
      # stdio proxy rather than the server's /mcp URL, so a repo bound with
      # `lific bind` picks its project. Auth: `lific login --url <url>`, once
      # per machine.
      lific = {
        type = "stdio";
        command = lib.getExe pkgs.lific;
        args = [ "mcp" "--remote" "--url" lificUrl ];
      };
    };
    context = ../memory.md;
  };

  home.file = skillFiles // {
    ".config/ccstatusline/settings.json".text = builtins.toJSON {
      version = 4;
      lines = [
        [
          { id = "1"; type = "model"; color = "cyan"; }
          { id = "2"; type = "separator"; }
          { id = "3"; type = "context-length"; color = "brightBlack"; }
          { id = "4"; type = "separator"; }
          { id = "5"; type = "git-branch"; color = "magenta"; }
          { id = "6"; type = "separator"; }
          { id = "7"; type = "git-changes"; color = "yellow"; }
          { id = "a5faa01e-18da-4ddc-b105-086822e66d9d"; type = "separator"; }
          { id = "b579ea7b-54b0-438c-837f-7875f740c361"; type = "output-style"; }
        ]
        [
          { id = "4a714199-de29-4bfa-9b47-47adbde22603"; type = "tokens-cached"; color = "yellow"; }
          { id = "29af9665-ccae-44a6-80b5-c304b1fb75ec"; type = "separator"; }
          { id = "78890ee1-29a2-4654-919b-a17d9f134510"; type = "tokens-total"; }
          { id = "19271ee5-4b52-4af5-8492-78e3aa3fb8fb"; type = "separator"; }
          { id = "87cbd4ab-efcd-4fd5-9f0c-7d0ab2ab4ee5"; type = "session-cost"; }
          { id = "9b8276a3-b6c6-425d-b9de-bdebf9e7a483"; type = "flex-separator"; }
          { id = "80782c4f-f16c-4eff-82a5-e5ef3b64fd27"; type = "block-timer"; }
          { id = "5b3c093c-1495-4db4-9bcf-09a068b89b98"; type = "separator"; }
          { id = "273ee9f5-7e76-4298-a679-33c13b50bb3a"; type = "session-clock"; }
        ]
        [ ]
        [ ]
      ];
      flexMode = "full-minus-40";
      compactThreshold = 60;
      colorLevel = 3;
      inheritSeparatorColors = false;
      globalBold = false;
      powerline = {
        enabled = false;
        separators = [ "" ];
        separatorInvertBackground = [ false ];
        startCaps = [ ];
        endCaps = [ ];
        autoAlign = false;
      };
    };
  };

  home.packages = [
    pkgs.llm-agents.ccstatusline
  ] ++ lib.optional (builtins.elem "rex-show" skills) pkgs.rex-show;
}
