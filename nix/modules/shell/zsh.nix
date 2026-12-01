{ config, ... }:
{
  users.defaultUserShell = config.programs.zsh.package;
  programs.zsh = {
    enable = true;
    autosuggestions.enable = true;
    syntaxHighlighting.enable = true;
    histSize = 100000;
    shellInit = ''
      # disable zsh's newuser startup script that prompts you to create
      # a ~/.z* file if missing
      zsh-newuser-install() { :; }
    '';
    interactiveShellInit = ''
      #! add from home config
      bindkey -e
    ''
    + builtins.readFile ../../.config/zsh/.zshrc;
  };
}
