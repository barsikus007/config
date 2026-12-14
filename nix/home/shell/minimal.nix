{
  lib,
  pkgs,
  config,
  flakePath,
  ...
}:
#! 90Mb
let
  aliases = import ./aliases.nix { inherit lib pkgs flakePath; };
  sharedAliases = aliases.sharedAliases // aliases.nixAliases;
  inherit (aliases) zshAliases;

  scriptAliases =
    pkgs.runCommand "script-aliases"
      {
        nativeBuildInputs = with pkgs; [ bun ];
        SCRIPTS_DIR = "${../../.config/scripts}";
        COMPLETERS_DIR = "${../../.config/scripts/lib/completions}";
      }
      ''
        mkdir -p $out/completions
        OUT_FILE=$out/script-aliases.sh COMPLETIONS_DIR=$out/completions bun ${../../hooks/compile-script-aliases.ts}
      '';
in
{
  imports = [
    ./bat.nix
    ./yazi.nix
  ];

  programs.nix-your-shell = {
    enable = true;
    nix-output-monitor.enable = true;
  };

  xdg.configFile."shell/".source = config.lib.file.mkOutOfStoreSymlink "${flakePath}/.config/shell/";
  xdg.configFile."scripts/".source =
    config.lib.file.mkOutOfStoreSymlink "${flakePath}/.config/scripts/";
  home.sessionPath = [ "${config.xdg.configHome}/scripts" ];
  home.shellAliases = sharedAliases;
  home.packages = with pkgs; [
    zsh-completions
    (pkgs.writeShellScriptBin "cli-copy" ''
      printf '\e]52;c;%s\a' "$(${pkgs.coreutils}/bin/base64 --wrap=0)"
    '')
  ];
  #? interpreter for ~/.config/scripts/*.ts, #? +41M on disk (97M logical)
  programs.bun.enable = true;
  programs.zsh = {
    enable = true;
    shellAliases = zshAliases;
    history = {
      #? cp ~/.config/zsh/.zsh_history ~/Sync/backup/.zsh_history_$(hostname)_$(date +%Y-%m-%d'_'%H_%M_%S).bak
      size = 100000;
    };
    autocd = true;
    # enableCompletion = true; #? default
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    plugins = with pkgs; [
      {
        name = "zsh-fzf-tab";
        src = zsh-fzf-tab;
        file = "share/fzf-tab/fzf-tab.plugin.zsh";
      }
    ];
    defaultKeymap = "emacs";
    envExtra = ''
      #! XDG_CONFIG_HOME is unset this early in .zshenv
      for file in "''${XDG_CONFIG_HOME:-$HOME/.config}"/shell/*.sh; do
        case "$file" in
          (*/script-aliases.sh) continue ;;
          (*/nix-utils.sh) emulate zsh -o ERR_RETURN -o NO_UNSET -o PIPE_FAIL -c 'source "$file"' ;;
          (*) source "$file" ;;
        esac
      done
      source "${scriptAliases}/script-aliases.sh"
      #? generated zsh completions for scripts/*.ts, compinit picks them up in .zshrc
      fpath+=("${scriptAliases}/completions")
    '';
    # TODO: zshrc is duplicated with system modules/shell/zsh.nix
    initContent = builtins.readFile ../../.config/zsh/.zshrc;
  };
  programs.bash = {
    enable = true;
    historySize = 100000;
    historyControl = [ "ignoreboth" ];
    initExtra = ''
      for file in "''${XDG_CONFIG_HOME:-$HOME/.config}"/shell/*.sh; do
        [[ "$file" == */script-aliases.sh ]] && continue
        source "$file"
      done
      source "${scriptAliases}/script-aliases.sh"
    '';
  };

  #? only what /etc/inputrc and readline defaults lack; nix repl uses editline, see packages/auto/libs/editline.nix
  programs.readline = {
    enable = true;
    bindings = {
      # alt + left / right
      "\\e[1;3D" = "backward-word";
      "\\e[1;3C" = "forward-word";

      # alt + delete
      "\\e[3;3~" = "kill-word";

      # ctrl + backspace / ctrl + delete
      "\\C-h" = "backward-kill-word";
      "\\e[3;5~" = "kill-word";
    };
  };

  programs.fd.enable = true;
  programs.fzf.enable = true;
  programs.ripgrep.enable = true;
  programs.zoxide = {
    enable = true;
    options = [ "--cmd cd" ];
  };

  programs.tmux = {
    enable = true;
    extraConfig = ''
      set -g mouse on
    '';
  };
  programs.zellij = {
    enable = true;
    settings = {
      scroll_buffer_size = 100000;
      show_startup_tips = false;
    };
  };

  programs.starship.enable = true;
  xdg.configFile."starship.toml".source =
    config.lib.file.mkOutOfStoreSymlink "${flakePath}/.config/starship.toml";
  xdg.configFile."starship/starship.bash" = {
    source = ../../.config/starship/starship.bash;
    executable = true;
  };

  programs.lazygit.enable = true;
  programs.btop = {
    enable = true;
    package = pkgs.btop.override {
      cudaSupport = pkgs.stdenv.hostPlatform.isx86_64;
      rocmSupport = pkgs.stdenv.hostPlatform.isx86_64;
    };
  };
}
