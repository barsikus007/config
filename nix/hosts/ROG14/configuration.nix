{
  lib,
  pkgs,
  config,
  inputs,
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

  #! modules here are bound to specific hardware features (including disks)
  imports = [
    ../laptop.nix
    ./asusd.nix
    ./gpu/tune.nix
    # TODO: PR: file for whole 2020th ga401, not just iv; https://github.com/NixOS/nixos-hardware/issues/1450
    #? https://github.com/NixOS/nixos-hardware/blob/master/asus/zephyrus/ga401iv/default.nix
    inputs.nixos-hardware.nixosModules.asus-zephyrus-ga401iv
    ./hardware-configuration.nix
    ./disk-config.nix
    ./impermanence.nix
    ./sops.nix
    ./ram-flex-channel.nix

    ../../modules/systemd-boot.nix
    ../../modules/zfs/compatible-kernel.nix
    ../../modules/zfs
    ../../modules/zfs/backup-source.nix
    ../../modules/zfs/hibernate.nix

    ../../modules/hardware/fingerprint.nix
    ../../modules/hardware/wifi-unlimited.nix
    ../../modules/services/power-profiles.nix
  ];
  home-manager.users.${username} = ./home.nix;

  services.sanoid.datasets = lib.genAttrs [ "zroot/persistent" ] (_: {
    use_template = [ "default" ];
  });

  boot.kernelParams = [
    #? cap GTT and TTM buffer allocations to prevent GPU memory bloat from starving RAM
    "ttm.pages_limit=2621440" # fourth (10 GiB) of RAM
  ];
  boot.initrd.systemd.emergencyAccess = true;

  #? build aarch64 derivations locally, e.g. the phone guest in hosts/android
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  hardware.amdgpu.opencl.enable = true;
  hardware.nvidia = {
    #? if GPU apps fail after suspend
    # powerManagement.enable = true;
    #? finer GPU power management
    powerManagement.finegrained = true;
  };

  custom.powerProfiles.actions.system =
    let
      cpupower = lib.getExe config.boot.kernelPackages.cpupower;
      asusctl = lib.getExe' pkgs.asusctl "asusctl";
      #? enable/disable anime powersave animation, asus-only
      asusctlAnime = state: "${asusctl} anime --enable-powersave-anim ${state}";
    in
    {
      performance = /* shell */ ''
        ${cpupower} frequency-set --governor performance
        ${asusctlAnime "true"}
      '';
      balanced = /* shell */ ''
        ${cpupower} frequency-set --governor ${config.powerManagement.cpuFreqGovernor}
        ${asusctlAnime "true"}
      '';
      powerSaver = /* shell */ ''
        ${cpupower} frequency-set --governor powersave
        ${asusctlAnime "false"}
      '';
    };

  #? asusd USB handle to AniMe (ITE 193b) dies after resume; hid-generic reclaims iface 0
  #? the N-KEY backlight ignores brightness changes after S3 until hid-asus reinitializes interface 1.2
  powerManagement.resumeCommands =
    let
      systemctl = lib.getExe' config.systemd.package "systemctl";
      asusctl = lib.getExe' pkgs.asusctl "asusctl";
    in
    /* shell */ ''
      driver=/sys/bus/hid/drivers/asus
      for device in /sys/bus/usb/devices/*:1.2/0003:0B05:1866.*; do
        id="''${device##*/}"
        [ -L "$driver/$id" ] || continue
        {
          printf '%s\n' "$id" > "$driver/unbind" &&
            printf '%s\n' "$id" > "$driver/bind"
        } || printf 'Failed to rebind ASUS keyboard HID interface: %s\n' "$id" >&2
        break
      done
      ${systemctl} restart asusd.service
      ${asusctl} leds set off
    '';

  #? default is "mem standby freeze", so a failed suspend falls through to s2idle,
  #? which this firmware cannot do (FADT has no low-power S0) and amdgpu rejects
  #? after a deep attempt anyway (Unsupported suspend state 1)
  #? the fallback can only burn another 20s of kernel freezer timeout, never succeed
  systemd.sleep.settings.Sleep.SuspendState = "mem";

  #? disable device specific 4.2 GHz boost
  systemd.tmpfiles.rules = [
    "w /sys/devices/system/cpu/cpufreq/boost - - - - 0"
  ];

  #? use Fn+Arrows buttons as Home/End/PgUp/PgDown
  services.udev.extraHwdb = ''
    #? https://opengamingcollective.github.io/asusctl/faq/keyboard.html#can-i-re-map-the-arrow-keys
    evdev:name:*:dmi:bvn*:bvr*:bd*:svnASUS*:pn*:*
      KEYBOARD_KEY_ff3100c4=pageup    # Fn+Up
      KEYBOARD_KEY_ff3100c5=pagedown  # Fn+Down
  '';
  #? others in https://github.com/NixOS/nixos-hardware/blob/41c6b421bdc301b2624486e11905c9af7b8ec68e/asus/zephyrus/ga401iv/default.nix#L34
}
