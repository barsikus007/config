{
  config,
  inputs,
  lib,
  pkgs,
  username,
  ...
}:
#? ZFS pool was created manually on nvme0n1p3:
#?
#? echo -n "PASSPHRASE" > /tmp/secret.key && chmod 600 /tmp/secret.key
#? # remove -R /mnt
#? {
#?   grep "zpool create" $(nix build ./nix#nixosConfigurations.ROG14.config.system.build.diskoScript --print-out-paths) --after-context=4
#?   echo /dev/disk/by-id/nvme-Force_MP510_210482470001292050F3-part3
#? }
#? zfs snapshot zroot/root@blank
#?
#? grep "zfs create" $(nix build ./nix#nixosConfigurations.ROG14.config.system.build.diskoScript --print-out-paths) --after-context=2
#? zfs change-key -o keylocation=prompt zroot
let
  user = config.users.users.${username};
  uid = toString user.uid;
  gid = toString config.users.groups.${user.group}.gid;

  #? https://wiki.archlinux.org/title/NTFS-3G#Linux_compatible_permissions
  sid = "S-1-5-21-2891596990-1220146427-2962973337";
  ntfsUserMapping = pkgs.writeText "ntfs-usermapping" ''
    ${uid}::${sid}-1001
    :${gid}:${sid}-513
    ::${sid}-10000
  '';
in
{
  imports = [
    inputs.disko.nixosModules.disko

    ./impermanence.nix
    ../../modules/zfs
    ../../modules/zfs/backup-source.nix
    ../../modules/zfs/hibernate.nix
  ];

  services.sanoid.datasets = lib.genAttrs [ "zroot/persistent" ] (_: {
    use_template = [ "default" ];
  });
  # TODO: unstable: remove after zfs 2.4.6
  #? linux 7.3 keeps the initrd mountpoint (/sysroot), so .zfs/snapshot automount fails
  #? https://github.com/openzfs/zfs/issues/20154
  #? fix: https://github.com/openzfs/zfs/pull/20210
  #! sudo mount.zfs -s -o remount zroot/persistent /persistent/
  systemd.services.zfs-snapshot-automount-fix = {
    wantedBy = [ "multi-user.target" ];
    after = [
      "local-fs.target"
      "zfs-mount.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${lib.getExe' config.boot.zfs.package "mount.zfs"} -s -o remount zroot/persistent /persistent/";
    };
  };

  #? macOS partition, the driver stays read-only without `readwrite`
  boot.supportedFilesystems = [ "apfs" ];
  #? files there belong to macOS users, map them to the user who mounts it in the file manager
  services.udisks2.settings."mount_options.conf".defaults = {
    apfs_allow = "uid=$UID,gid=$GID";
    apfs_defaults = "uid=$UID,gid=$GID";
  };

  disko.devices = {
    disk = {
      nvme = {
        device = "/dev/disk/by-id/nvme-Force_MP510_210482470001292050F3";
        destroy = false;
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              size = "1G";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = [ "umask=0077" ];
              };
            };
            swap = {
              size = "40G";
              type = "8309";
              content = {
                type = "luks";
                name = "swap";
                passwordFile = "/tmp/secret.key"; # ? same passphrase as zroot, read only by luksFormat
                extraFormatArgs = [ "--type luks2" ];
                content = {
                  type = "swap";
                  resumeDevice = true;
                };
              };
            };
            zfs = {
              size = "100%";
              content = {
                type = "zfs";
                pool = "zroot";
              };
            };
          };
        };
      };
    };
    nodev = {
      "/run/media/${username}/System" = {
        fsType = "ntfs-3g";
        device = "/dev/disk/by-label/System";
        mountOptions = [
          "rw"
          "nofail"
          "usermapping=${ntfsUserMapping}"
        ];
      };
      "/run/media/${username}/NAS" = {
        #? https://wiki.nixos.org/wiki/Samba#CIFS_mount_configuration
        #! sudo systemctl restart run-media-$USER-NAS.automount
        fsType = "cifs";
        device = "//NAS.lan/storage";
        mountOptions = [
          #? this section prevents hanging on network split
          "x-systemd.automount"
          #! irresponsible mount hangs caller for timeout (default 90s)
          "x-systemd.mount-timeout=5s"
          #! helps with fails on boot
          "x-systemd.requires=network-online.target"
          #? hide from dolphin devices list to avoid unprivileged mount error
          "x-gvfs-hide"

          #? https://man7.org/linux/man-pages/man8/mount.cifs.8.html
          #! cifs declares a server dead only after 3*echo_interval, so the 60s
          #! default means 180s of blocked kernel freezer on every suspend attempt
          #! 10 cuts that to 30s, still over the 20s freezer timeout
          "echo_interval=10"
          "credentials=${config.sops.templates."smb-credentials".path}"
          "uid=${uid}"
          "gid=${gid}"
          #? avoid server lock roundtrips and Wi-Fi bufferbloat
          "nobrl"
          "wsize=65536"
        ];
      };
    };
    zpool = {
      "zroot" = {
        options = {
          ashift = "12";
          autotrim = "on";
        };
        rootFsOptions = {
          mountpoint = "none";
          compression = "zstd";
          atime = "off";
          acltype = "posixacl";
          xattr = "sa";
          encryption = "aes-256-gcm";
          keyformat = "passphrase";
          keylocation = "file:///tmp/secret.key";
        };
        postCreateHook = "zfs change-key -o keylocation=prompt zroot";

        datasets = {
          "root" = {
            type = "zfs_fs";
            mountpoint = "/";
            postCreateHook = "zfs list -t snapshot | grep --quiet zroot/root@blank || zfs snapshot zroot/root@blank";
          };
          "nix" = {
            type = "zfs_fs";
            mountpoint = "/nix";
          };
          "persistent" = {
            type = "zfs_fs";
            mountpoint = "/persistent";
          };
          "shit" = {
            type = "zfs_fs";
            mountpoint = "/shit";
          };
          "tank" = {
            type = "zfs_fs";
            options = {
              mountpoint = "none";
              normalization = "formC";
            };
          };
          "tank/storage" = {
            type = "zfs_fs";
            mountpoint = "/tank/storage";
          };
          "vms" = {
            type = "zfs_fs";
            options = {
              mountpoint = "none";
              primarycache = "metadata";
            };
          };
          "vms/win10" = {
            type = "zfs_volume";
            size = "60G";
            extraArgs = [ "-s" ];
            options = {
              volblocksize = "16k";
            };
          };
        };
      };
    };
  };

  systemd.tmpfiles.rules = [
    "d /tank/storage 0755 ${username} ${user.group} -"
  ];
}
