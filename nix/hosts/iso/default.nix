{
  lib,
  pkgs,
  config,
  ...
}:
#? https://wiki.nixos.org/wiki/Creating_a_NixOS_live_CD
{
  imports = [
    ../.
    ../../modules/home-manager/simple.nix
    #? to compile completions at NixOS buildtime
    ../../shared/zsh-compinit.nix
  ];
  environment.systemPackages = import ../../shared/lists { inherit pkgs; };

  system.stateVersion = config.system.nixos.release;

  #? nixos-anywhere breaks on non-POSIX login shells (e.g. zsh nomatch on local?root=/mnt),
  #? so keep bash for non-interactive SSH and switch interactive sessions to zsh
  users.defaultUserShell = lib.mkForce pkgs.bashInteractive;
  programs.bash.interactiveShellInit = ''
    if [[ $(< "/proc/$PPID/comm") != "zsh" ]]; then
      SHELL=${lib.getExe config.programs.zsh.package} exec ${lib.getExe config.programs.zsh.package}
    fi
  '';
}
