{
  lib,
  pkgs,
  username,
  ...
}:
{
  #? ZFS requires networking.hostId to be set
  networking.hostId = "20260425";

  networking.hostName = "NAS";
  time.timeZone = "Europe/Moscow";

  environment.systemPackages = builtins.concatLists (
    map (pkgsList: import pkgsList { inherit pkgs; }) [
      ../../shared/lists
      ../../shared/lists/12_python.nix
    ]
  );

  imports = [
    ../extra.nix
    ../gpu.nix
    ./hardware-configuration.nix
    ./disk-config.nix
    ./impermanence.nix
    ./sops.nix

    ../../modules/systemd-boot.nix
    ../../modules/zfs
    ../../modules/zfs/backup-target.nix

    #? see modules/nas/README.md before renaming apps or changing zones
    ../../modules/nas

    #! read warning inside module below
    ../../modules/ssh-initrd.nix
  ];
  home-manager.users.${username} = ./home.nix;

  services.sanoid.datasets = lib.genAttrs [ "tank/apps" "tank/storage" "zroot/persistent" ] (_: {
    use_template = [ "default" ];
  });

  security.sudo.wheelNeedsPassword = false;
  nas = {
    edge.enable = true;
    edge.routerIp = "10.14.88.1";
    #? the Nextcloud AIO mastercontainer stays on docker outside the registry
    nextcloud.enable = true;
    #? the RX 400/500 (Polaris) is too old for the ROCm image: with it only 29 of 16.5k photos ever got recognized
    immich.hwaccelMl = "cpu";
    apps = {
      authelia.enable = true;
      lldap.enable = true;
      crowdsec.enable = true;
      portal.enable = true;
      whoami.enable = true;
      syncthing.enable = true;
      immich.enable = true;
      lampac.enable = true;
      loki.enable = true;
      grafana.enable = true;
      prometheus.enable = true;
      filebrowser.enable = true;
      glances.enable = true;
      scrutiny.enable = true;
      jellyfin.enable = true;
      quartz.enable = true;
      rustdesk.enable = true;
      transmission.enable = true;
      hermes.enable = true;
      browser-node.enable = true;
      omniroute.enable = true;
      tubesync.enable = true;
      forgejo.enable = true;
      home-assistant.enable = true;
      browser.enable = true;
    };
  };
  networking.fqdn = "ogurez.ipv64.net";

  networking.useDHCP = true;
  networking.nftables.enable = true;
  networking.dhcpcd.denyInterfaces = [
    "veth*"
    "br-*"
    "docker*"
  ];

  #? keep NetBIOS broadcasts off app bridges without restricting smbd
  services.samba.nmbd.extraArgs = [ "--option=interfaces=en*" ];

  #? r8169 defaults to Wake-on: d; networking.interfaces.<name>.wakeOnLan conflicts with boot.initrd.network
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="net", DRIVERS=="r8169", RUN+="${lib.getExe pkgs.ethtool} --change $name wol g"
  '';

  hardware.bluetooth.enable = true;

  hardware.i2c.enable = true;
  boot.kernelModules = [ "i2c-piix4" ]; # ? from `services.hardware.openrgb.enable`
  systemd.services.openrgb-turn-off = {
    description = "Turn off the lights via OpenRGB";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${lib.getExe pkgs.openrgb} --noautoconnect --device 0 --mode static --color 000000 --device 1 --mode direct --color 000000 --device 2 --mode direct --color 000000";
    };
    wantedBy = [ "multi-user.target" ];
  };

  #? https://wiki.nixos.org/wiki/Linux_kernel#Enable_SysRq
  boot.kernel.sysctl."kernel.sysrq" = true;

  #? hardware watchdog recovery and panic dump to efi_pstore
  systemd.settings.Manager.RuntimeWatchdogSec = "30s";
  boot.kernel.sysctl."kernel.hardlockup_panic" = 1;
  boot.kernelParams = [ "panic=10" ];
}
