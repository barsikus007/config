{ lib, config, ... }:
let
  cfg = config.nas;
  app = cfg.apps.jellyfin;
in
{
  config = lib.mkMerge [
    {
      nas.apps.jellyfin = {
        allow = lib.optional (cfg.apps.lldap.enable or false) "lldap:3890";
        #? nfo and covers are written next to the media
        storage."downloads/media" = "rw";
        hardening = {
          gpu = true;
          #? .NET runtime requires W^X allocation for JIT
          jit = true;
          #? library paths in the jellyfin database are /data/... since the docker days
          extra.bindPaths = [ "${app.storageSources."downloads/media"}:/data" ];
        };
        route = {
          subdomain = "media";
          portal = {
            section = "media";
            order = 10;
          };
          port = 8096;
          authelia = false;
        };
      };
    }
    (lib.mkIf app.enable {
      services.jellyfin = {
        enable = true;
        inherit (app) user group;

        dataDir = "${app.dataDir}/data";
        configDir = app.dataDir;
        cacheDir = "${app.dataDir}/cache";
        logDir = "${app.dataDir}/log";
      };

      systemd.tmpfiles.rules = [
        #? https://app.crowdsec.net/hub/author/LePresidente/collections/jellyfin
        "L+ ${app.dataDir}/logging.json - - - - ${./jellyfin/logging.json}"
      ];

      systemd.services.jellyfin.environment = {
        JELLYFIN_PublishedServerUrl = "https://media.${config.networking.fqdn}";
        JELLYFIN_LOG_DIR = "${app.dataDir}/log";
      };
    })
  ];
}
