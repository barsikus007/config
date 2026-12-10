{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.programs.bat;
in
{
  programs.bat = {
    enable = true;
    extraPackages = with pkgs.bat-extras; [ batgrep ];
  };
  #? bat ships its default syntaxes and themes in the binary
  home.activation.batCache = lib.mkIf (cfg.themes == { } && cfg.syntaxes == { }) (lib.mkForce "");
  home.shellAliases = {
    batsh = "bat --language=sh";
    cat = "bat --style=plain";
    ccat = ''\command cat'';
  };
  #? https://github.com/sharkdp/bat#highlighting---help-messages
  programs.zsh.initContent = ''
    alias -g -- --help='--help 2>&1 | bat --language=help --style=plain'
  '';
  programs.lesspipe.enable = true;
  home.sessionVariables = {
    PAGER = "bat";
    LESS = "--mouse";
  };
}
