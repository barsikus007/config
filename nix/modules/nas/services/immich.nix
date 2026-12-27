#? native Immich with a fresh database in the shared postgres, ML on the CPU or on ROCm in podman
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nas;
  immichCfg = cfg.immich;
  app = cfg.apps.immich;
  rocm = immichCfg.hwaccelMl == "rocm";
in
{
  config = lib.mkMerge [
    {
      #? postgres, ML and the album creator follow immich
      nas.apps = {
        postgres.enable = lib.mkIf app.enable true;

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
            subdomain = "photo";
            portal = {
              section = "media";
              order = 15;
            };
            port = 2283;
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
            image = "salvoxia/immich-folder-album-creator:3.0.0";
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
        #? settings from here are locked on the admin settings page, the rest stays editable there
        #? https://docs.immich.app/install/config-file/
        settings = {
          #? always serve originals: copies cost CPU time and disk space, a browser without HEVC cannot play such videos
          ffmpeg.transcode = "disabled";
          storageTemplate = {
            enabled = true;
            template = "{{y}}/{{MM}}/{{dd}}/{{filename}}";
          };
          #? pick up new files of the external library at once, not only by the nightly scan
          library.watch.enabled = true;
          #? base of the share links, also when Immich is opened by another address
          server.externalDomain = "https://${app.route.subdomain}.${config.networking.fqdn}";
          #! Immich does not reindex after a model change: run Smart Search > Missing and OCR > All in Job Queues
          machineLearning = {
            #? the default understands only English
            clip.modelName = "ViT-B-16-SigLIP2__webli";
            #? Russian, Ukrainian, Belarusian and English
            ocr.modelName = "ESLAV__PP-OCRv5_mobile";

            #? defaults, uncomment to change
            # facialRecognition = {
            #   modelName = "buffalo_l";
            #   maxDistance = 0.5;
            #   minFaces = 3;
            # };
            # duplicateDetection.maxDistance = 0.01;
          };

          #? defaults, uncomment to change
          # library.scan.cronExpression = "0 0 * * *";
          # server.loginPageMessage = "";
          # server.publicUsers = true;
          # trash.days = 30;
          # user.deleteDelay = 7;
          # backup.database = {
          #   cronExpression = "0 02 * * *";
          #   keepLastAmount = 14;
          # };
          # image = {
          #   thumbnail.size = 250;
          #   preview.size = 1440;
          #   fullsize.enabled = false;
          # };
          # job.thumbnailGeneration.concurrency = 3;
          # metadata.faces.import = false;
          # map.enabled = true;
          # reverseGeocoding.enabled = true;
          # passwordLogin.enabled = true;
          # theme.customCss = "";
        };
      };

      #? the unit of redis is a unit of the app: its own account is the app account
      services.redis.servers.immich = { inherit (app) user group; };

      systemd.tmpfiles.rules = [
        "d ${config.services.immich.mediaLocation} 0700 ${app.user} ${app.group} -"
      ];
    })
  ];
}
