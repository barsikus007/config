{
  config,
  lib,
  pkgs,
  ...
}:
let
  opencore = pkgs.callPackage ../../packages/opencore { };
  esp = config.boot.loader.efi.efiSysMountPoint;
  cp = lib.getExe' pkgs.coreutils "cp";
  rm = lib.getExe' pkgs.coreutils "rm";
  sops = lib.getExe pkgs.sops;

  setSerials = pkgs.writers.writePython3 "opencore-set-serials" { } ''
    import json
    import plistlib
    import sys
    from pathlib import Path

    path = Path(sys.argv[1])
    serials = json.load(sys.stdin)
    config = plistlib.loads(path.read_bytes())
    generic = config["PlatformInfo"]["Generic"]
    for key in ("MLB", "SystemSerialNumber", "SystemUUID"):
        generic[key] = serials[key]
    generic["ROM"] = bytes.fromhex(serials["ROM"].replace(":", ""))
    path.write_bytes(plistlib.dumps(config, sort_keys=False))
  '';
in
{
  boot.loader.systemd-boot = {
    extraEntries."opencore.conf" = ''
      title macOS
      efi /EFI/OC/OpenCore.efi
      sort-key o_opencore
    '';
    #! copy only OC, EFI/BOOT there belongs to systemd-boot
    #? decrypts here because sops-nix creates /run/secrets after the bootloader install
    extraInstallCommands = ''
      ${rm} --recursive --force ${esp}/EFI/OC/
      ${cp} --recursive --no-preserve=mode ${opencore}/EFI/OC/ ${esp}/EFI/
      if serials=$(SOPS_AGE_KEY_FILE=${config.sops.age.keyFile} ${sops} decrypt --extract '["hosts"]["${config.system.name}"]["opencore"]' --output-type json ${config.sops.defaultSopsFile}); then
        printf '%s' "$serials" | ${setSerials} ${esp}/EFI/OC/config.plist
      else
        echo "opencore: could not read serials from sops, keeping placeholders" >&2
      fi
    '';
  };
}
