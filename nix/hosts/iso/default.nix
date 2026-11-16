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

  users.defaultUserShell = lib.mkForce pkgs.bashInteractive;
}
