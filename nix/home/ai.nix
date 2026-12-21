{
  lib,
  pkgs,
  config,
  flakePath,
  ...
}:
let
  instructions = config.lib.file.mkOutOfStoreSymlink "${flakePath}/.config/claude/AGENTS.md";
  openspecSkills = pkgs.runCommandLocal "openspec-skills" { } ''
    mkdir "$out"
    ln --symbolic ${pkgs.openspec.src}/skills/*/ "$out/"
  '';
in
{
  custom.persist.home.directories = [ ".gemini" ];

  xdg.configFile = {
    "claude/.claude.json".merge = {
      hasCompletedOnboarding = true;
    };
    "claude/CLAUDE.md".source =
      config.lib.file.mkOutOfStoreSymlink "${flakePath}/.config/claude/CLAUDE.md";
    "claude/AGENTS.md".source = instructions;
    "codex/AGENTS.md".source = instructions;
  };
  # home.file = {
  #   ".copilot/copilot-instructions.md".source = instructions;
  #   ".gemini/GEMINI.md".source = instructions;
  # };

  home.packages = with pkgs; [
    openspec
    mcp-nixos
    #! https://github.com/can1357/oh-my-pi/pull/21000
    # (pkgs.writeShellScriptBin "omp" ''
    #   target_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/omp"
    #   mkdir --parents "$target_dir"

    #   bind_args=()
    #   shopt -s nullglob dotglob
    #   for entry in "$HOME"/*; do
    #     [ "$entry" = "$HOME/.omp" ] && continue
    #     if [ -L "$entry" ]; then
    #       target="$(readlink "$entry")"
    #       bind_args+=(--symlink "$target" "$entry")
    #     elif [ -e "$entry" ]; then
    #       bind_args+=(--bind "$entry" "$entry")
    #     fi
    #   done
    #   shopt -u nullglob dotglob

    #   exec ${lib.getExe pkgs.bubblewrap} \
    #     --dev-bind / / \
    #     --tmpfs "$HOME" \
    #     "''${bind_args[@]}" \
    #     --bind "$target_dir" "$HOME/.omp" \
    #     ${lib.getExe pkgs.omp} "$@"
    # '')
  ];
  programs.mcp = {
    enable = true;
    servers = {
      mcp-nixos.command = lib.getExe pkgs.mcp-nixos;
    };
  };

  programs.antigravity-cli.enable = true;
  programs.claude-code = {
    enable = true;
    package =
      (pkgs.writeShellScriptBin "claude" ''
        exec ${lib.getExe pkgs.bun} x @anthropic-ai/claude-code@next "$@"
      '')
      // {
        #? disable eval warn
        version = "2.1.157";
      };
    mutableSettings = true;
    enableMcpIntegration = true;
    skills = openspecSkills;
    hooks = {
      "notify.sh" =
        let
          notify-send = lib.getExe' pkgs.libnotify "notify-send";
          timeout = lib.getExe' pkgs.coreutils "timeout";
        in
        /* shell */ ''
          #!${lib.getExe pkgs.bash}

          # run detached in subshell so claude code never blocks
          (
            proj="$(basename "$PWD")"
            action=$(${timeout} 60s ${notify-send} \
              --app-name='Claude Code' \
              --action=default=Focus \
              "Claude Code" \
              "$@")

            if [ -n "$action" ]; then
              wid=$(${lib.getExe pkgs.niri} msg --json windows | ${lib.getExe pkgs.jq} --raw-output --arg proj "$proj" '
                ([.[] | select(.app_id == "code" and (.title | test("(^| - )" + $proj + " - Visual Studio Code$")))] +
                 [.[] | select(.app_id == "code")] | .[0].id) // empty
              ')
              [ -n "$wid" ] && ${lib.getExe pkgs.niri} msg action focus-window --id "$wid"
            fi
          ) >/dev/null 2>&1 &
        '';
    };
    settings = {
      cleanupPeriodDays = 365;
      attribution = {
        commit = "";
        pr = "";
      };
      timeFormat = "24-hour";
      tui = "fullscreen";
      env = {
        CLAUDE_CODE_AUTO_MODE_SERVER = "0";
        CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1";
        DISABLE_TELEMETRY = "1";
      };
      permissions.allow = [
        "WebFetch(domain:github.com)"
        "WebFetch(domain:github.io)"
        "WebFetch(domain:raw.githubusercontent.com)"
        "WebFetch(domain:readthedocs.io)"
        "WebFetch(domain:mozilla.org)"

        "WebSearch"

        "mcp__mcp-nixos"
        "Read(//nix/store/**)"
        "Bash(nix path-info *)"
        "Bash(nix search *)"
        "Bash(nixos-rebuild dry-build *)"

        "Read(//tmp/**)"
        "Edit(//tmp/**)"

        "Bash(fd -- *)"
        "Bash(fd --hidden -- *)"
        "Bash(rg --no-config -- *)"
        "Bash(rg --no-config --line-number -- *)"
        "Bash(rg --no-config --files -- *)"
        "Bash(gh search *)"
        "Bash(git status *)"

        "Bash(systemctl show *)"
        "Bash(systemctl status *)"
        "Bash(systemctl list-timers *)"
        "Bash(systemctl --user status *)"
        "Bash(systemctl --user show-environment)"
        "Bash(systemctl --user list-units *)"
        "Bash(systemctl --user list-timers *)"
        "Bash(journalctl *)"

        "Bash(dmesg *)"
        "Bash(lsmod)"
        "Bash(iw dev *)"
        "Bash(crontab -l)"
      ];
      hooks = {
        Stop = [
          {
            hooks = [
              {
                type = "command";
                command = "${config.xdg.configHome}/claude/hooks/notify.sh 'done'";
              }
            ];
          }
        ];
        PermissionRequest = [
          {
            hooks = [
              {
                type = "command";
                command = "${config.xdg.configHome}/claude/hooks/notify.sh --urgency=critical 'permission required'";
              }
            ];
          }
        ];
        PreToolUse = [
          {
            matcher = "AskUserQuestion";
            hooks = [
              {
                type = "command";
                command = "${config.xdg.configHome}/claude/hooks/notify.sh --urgency=critical 'waiting for input'";
              }
            ];
          }
        ];
      };
    };
  };
  programs.codex = {
    enable = true;
    skills = openspecSkills;
  };
}
