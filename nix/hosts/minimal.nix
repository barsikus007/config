{
  lib,
  pkgs,
  config,
  ...
}:
#! 13Mb
#? config for userless hosts
{
  imports = [
    ../shared/options.nix
    ../modules/nixpkgs.nix

    ../modules/ssh-secure.nix
    #! 150Kb
    ../shared/nix.nix
    ../modules/home-manager/nixos.nix
  ];

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

  #? https://nixos.org/manual/nixos/unstable/release-notes
  system.stateVersion = lib.mkDefault "26.11";

  hardware.ksm.enable = lib.mkDefault true;

  security.polkit.enablePkexecWrapper = lib.mkDefault true;

  i18n.defaultLocale = "C.UTF-8";
  #? ISO time
  i18n.extraLocaleSettings.LC_TIME = lib.mkDefault "en_DK.UTF-8";
  console.font = "LatArCyrHeb-16";
  services.xserver.xkb = {
    layout = "us,ru";
    options = "grp:win_space_toggle,grp:caps_toggle,grp_led:caps";
  };
  #! https://github.com/NixOS/nixpkgs/issues/529189
  console.useXkbConfig = true;

  #? many tools (Python stdlib, uv) hardcode /etc/ssl/cert.pem
  environment.etc."ssl/cert.pem".source = "/etc/ssl/certs/ca-bundle.crt";

  environment.systemPackages = import ../shared/lists/00_essential.nix { inherit pkgs; };

  #! 80Kb
  programs.nix-ld.enable = true;

  #? hosts with nh manage cleanup via programs.nh.clean, which asserts nix.gc is off
  nix.gc = {
    automatic = !config.programs.nh.enable;
    options = "--delete-older-than 7d";
  };
}
