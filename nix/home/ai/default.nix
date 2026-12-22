{
  lib,
  pkgs,
  config,
  flakePath,
  ...
}:
let
  instructions = config.lib.file.mkOutOfStoreSymlink "${flakePath}/.config/claude/AGENTS.md";
in
{
  xdg.configFile = {
    "claude/.claude.json".merge = {
      hasCompletedOnboarding = true;
    };
    "claude/CLAUDE.md".source =
      config.lib.file.mkOutOfStoreSymlink "${flakePath}/.config/claude/CLAUDE.md";
    "claude/AGENTS.md".source = instructions;
    "claude/SOUL.md".source = config.lib.file.mkOutOfStoreSymlink "${flakePath}/.config/claude/SOUL.md";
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
}
