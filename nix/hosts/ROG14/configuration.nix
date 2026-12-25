{
  lib,
  pkgs,
  username,
  ...
}:
{
  #? ZFS requires networking.hostId to be set
  networking.hostId = "707c2d72";

  networking.hostName = "ROG14";

  custom = {
    isAsus = true;
    isDev = true;
    # blur.enable = true;
  };

  environment.systemPackages = builtins.concatLists (
    map (pkgsList: import pkgsList { inherit pkgs; }) [
      ../../shared/lists
      ../../shared/lists/10_extra.nix
      ../../shared/lists/99_test.nix
    ]
  );

  imports = [
    ../../modules/zfs/compatible-kernel.nix

    #? hardware-based features
    ./hardware-configuration.nix
    ./disk-config.nix
    ./sops.nix

    ../../modules/profiles/common.nix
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
