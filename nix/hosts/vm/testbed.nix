{ lib, username, ... }:
#? ROG14 without its hardware, secrets and everything useless in a guest
{
  disabledModules = [
    ../ROG14/hardware-configuration.nix
    ../ROG14/disk-config.nix
    ../ROG14/sops.nix
    ../ROG14/opencore.nix

    ../../modules/profiles/complete-packages.nix
    ../../modules/profiles/network.nix
    ../../modules/profiles/virt.nix
    ../../modules/profiles/gaming.nix

    #? profiles/common.nix
    ../../modules/java.nix

    #? profiles/desktop.nix
    ../../modules/gui/remote.nix
    ../../modules/services/whisrs.nix
  ];
  imports = [
    ../ROG14/configuration.nix
    ./.

    #? the only part of the network profile that works without secrets
    ../../modules/network.nix
  ];

  networking.hostName = lib.mkForce "testbed";
  custom.isAsus = lib.mkForce false;

  #! -120Mb
  boot.binfmt.emulatedSystems = lib.mkForce [ ];

  home-manager.users.${username} = {
    disabledModules = [
      ../ROG14/home.nix

      #? profiles/desktop.nix
      ../../home/gui/keepassxc.nix
      ../../home/gui/vscode.nix
      ../../home/gui/browser/chromium.nix
      ../../home/gui/social
      ../../home/gui/office.nix
      ../../home/gui/bcompare.nix
    ];
    imports = [ ../../home/gui/browser/firefox-test.nix ];

    #? the other apps from the dock are disabled above
    programs.noctalia.settings.dock.pinned = lib.mkForce [
      "org.kde.dolphin"
      "org.wezfurlong.wezterm"
      "firefox"
      "neovide"
    ];
  };

  users.users.${username}.initialPassword = "0";

  virtualisation.vmVariant.virtualisation = {
    diskImage = null;
    memorySize = 8 * 1024;
    cores = 8;
  };
}
