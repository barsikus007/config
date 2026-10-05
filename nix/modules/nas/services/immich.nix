#? native Immich with a fresh database in the shared postgres, ML on the CPU or on ROCm in podman
{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.nas;
  immichCfg = cfg.immich;
  app = cfg.apps.immich;
  pg = cfg.apps.postgres;
  rocm = immichCfg.hwaccelMl == "rocm";
in
{
  config = lib.mkMerge [
    {
      #? postgres, ML and the album creator follow immich
      nas.apps = {
        postgres = {
          enable = lib.mkDefault app.enable;
          units = [ "postgresql" ];
        };

        immich = {
          allow = lib.optional rocm "immich-ml:3003";
          units = [
            "immich-server"
            "redis-immich"
          ]
          ++ lib.optional (immichCfg.hwaccelMl == "cpu") "immich-machine-learning";
          storage."data/media" = "ro";
          #? VA-API transcoding; Node
          hardening = {
            gpu = true;
            jit = true;
          };
          route = {
            portal = {
              section = "media";
              order = 15;
            };
            port = 2283;
            aliases = [ "photo" ];
            authelia = false;
            transport = "long-timeout@file";
          };
        };

        #? the nixpkgs ML package has no ROCm
        immich-ml = {
          enable = lib.mkDefault (app.enable && rocm);
          hardening.gpu = true;
          container = {
            image = "ghcr.io/immich-app/immich-machine-learning:v${pkgs.immich.version}-rocm";
            volumes = [ "${cfg.apps.immich-ml.dataDir}/cache/:/cache/" ];
          };
        };

        immich-album-creator = {
          enable = lib.mkDefault app.enable;
          allow = [ "immich:${toString app.route.port}" ];
          containerUid = 1000;
          #? as before (user 1000:100), the gid maps to the app group
          containerGid = 100;
          container = {
            image = "salvoxia/immich-folder-album-creator:2.1.0";
            user = "1000:100";
            #? the script works through the API only: ROOT_PATH is the library as Immich sees it, i.e. the host path
            environment = {
              API_URL = "http://immich:${toString app.route.port}/api";
              API_KEY_FILE = "/data/api-key";
              ROOT_PATH = "${immichCfg.mediaDir}/";
              ALBUM_LEVELS = "10";
              ALBUM_SEPARATOR = "/";
              FIND_ASSETS_IN_ALBUMS = "True";
              CRON_EXPRESSION = "0 * * * *";
            };
            volumes = [ "${cfg.apps.immich-album-creator.dataDir}/:/data/:ro" ];
          };
        };
      };
    }

    (lib.mkIf pg.enable {
      services.postgresql.dataDir = "${pg.dataDir}/${config.services.postgresql.package.psqlSchema}";
    })

    (lib.mkIf app.enable {
      services.immich = {
        enable = true;
        inherit (app) user group;
        #? inside its own netns
        host = "0.0.0.0";
        #? the new directory: the old server/, database/, model-cache/ stay untouched
        mediaLocation = "${app.dataDir}/media";
        accelerationDevices = cfg.gpuDevices;
        machine-learning.enable = immichCfg.hwaccelMl == "cpu";
        environment.IMMICH_MACHINE_LEARNING_URL = lib.mkIf rocm (lib.mkForce "http://immich-ml:3003");
      };

      #? the unit of redis is a unit of the app: its own account is the app account
      services.redis.servers.immich = { inherit (app) user group; };

      systemd.tmpfiles.rules = [
        "d ${config.services.immich.mediaLocation} 0700 ${app.user} ${app.group} -"
      ];
    })
  ];
}
