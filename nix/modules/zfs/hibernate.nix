{
  lib,
  pkgs,
  config,
  ...
}:
let
  rootPool = lib.head (lib.splitString "/" config.fileSystems."/".device);
  askPassword = lib.getExe' config.boot.initrd.systemd.package "systemd-ask-password";
  zfs = "${config.boot.zfs.package}/sbin/zfs";
in
{
  boot.zfs.unsafeAllowHibernation = true;

  #? ARC eviction can continue after the shrinker reports reclaimed pages
  #? a sleep hook: a unit before suspend-then-hibernate would drop caches on every lid close
  environment.etc."systemd/system-sleep/zfs-arc-shrink".source =
    pkgs.writeShellScript "zfs-arc-shrink" ''
      [ "$1" = pre ] || exit 0
      case "''${SYSTEMD_SLEEP_ACTION:-}" in
        (hibernate|hybrid-sleep) ;;
        (*) exit 0 ;;
      esac

      arcstats=/proc/spl/kstat/zfs/arcstats
      [ -r "$arcstats" ] || exit 0

      read_arcstat() {
        local key="$1"
        local name _type value
        while read -r name _type value; do
          if [ "$name" = "$key" ]; then
            printf '%s\n' "$value"
            return 0
          fi
        done < "$arcstats"
        return 1
      }

      ${lib.getExe' pkgs.coreutils "sync"}
      printf '3\n' > /proc/sys/vm/drop_caches
      target_size="$(read_arcstat c)"
      #? systemd-sleep waits for hooks without a timeout
      for ((i = 0; i < 300; i++)); do
        [ "$(read_arcstat size)" -gt "$target_size" ] || exit 0
        ${lib.getExe' pkgs.coreutils "sleep"} 0.1
      done
    '';

  #? importing the pool before resume can make its disk and memory states diverge
  boot.initrd.systemd.services."zfs-import-${rootPool}" = {
    after = [ "systemd-hibernate-resume.service" ];
    #! fail closed: without the resume device an import would change the pool under an
    #! image that a later boot still resumes
    requires = lib.mkIf (config.boot.resumeDevice != "") [ "systemd-hibernate-resume.service" ];
    #? systemd-cryptsetup caches the swap passphrase in root's user keyring
    serviceConfig.KeyringMode = "shared";
    postStart = ''
      ask() {
        ${askPassword} --timeout=0 "$@" "Enter key for ${rootPool}:" | ${zfs} load-key ${rootPool}
      }
      ask --keyname=cryptsetup --accept-cached && exit 0
      for _ in 1 2 3; do
        ask && exit 0
      done
      exit 1
    '';
  };

  #? the pool reuses the swap passphrase; the nixpkgs prompt can't read the cryptsetup cache
  boot.zfs.requestEncryptionCredentials = false;
}
