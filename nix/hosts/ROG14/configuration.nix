{ lib, username, ... }:
{
  #? ZFS requires networking.hostId to be set
  networking.hostId = "707c2d72";

  networking.hostName = "ROG14";

  custom = {
    isAsus = true;
    isDev = true;
    # blur.enable = true;
  };

  imports = [
    ../../modules/zfs/compatible-kernel.nix

    #? hardware-based features
    ./hardware-configuration.nix
    ./disk-config.nix
    ./sops.nix
    ./opencore.nix

    ../../modules/profiles/common.nix
    ../../modules/profiles/complete-packages.nix
    ../../modules/profiles/desktop.nix
    ../../modules/profiles/network.nix
    ../../modules/profiles/virt.nix
    ../../modules/profiles/gaming.nix

    ../../modules/desktop/manager/noctalia-niri.nix
  ];
  home-manager.users.${username} = ./home.nix;

  boot.initrd.systemd.emergencyAccess = true;

  #? build aarch64 derivations locally, e.g. the phone guest in hosts/android
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  programs.nh.clean.enable = lib.mkForce false;
}
