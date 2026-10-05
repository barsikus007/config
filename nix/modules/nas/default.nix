#? the NAS stack moved from docker compose (barsikus007/NAS) to NixOS
#? see ./README.md for app ownership, network access and recovery
{ lib, config, ... }:
let
  cfg = config.nas;
in
{
  imports = [
    ./options.nix

    ./network.nix

    ./apps

    ./edge.nix
  ]
  ++ lib.fileset.toList (lib.fileset.fileFilter (file: file.hasExt "nix") ./services);

  config = {
    #? the registry makes the directories of its apps itself, owned by the app account
    systemd.tmpfiles.rules = [
      "d ${cfg.appdataDir} 0755 root root -"
      "z ${cfg.appdataDir} 0755 root root -"
      "d ${cfg.storageDir} 0755 root root -"
      "z ${cfg.storageDir} 0755 root root -"
    ];
  };
}
