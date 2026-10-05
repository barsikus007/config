{ config, ... }:
let
  app = config.nas.apps.tubesync;
in
{
  config.nas.apps.tubesync = {
    storage."downloads/media/youtube" = "rw";
    #? no PUID in the compose, so the image runs as its own 911
    containerUid = 911;
    route = {
      subdomain = "youtube";
      portal = {
        section = "media";
        order = 30;
        name = "TubeSync";
      };
      port = 4848;
    };

    container = {
      image = "ghcr.io/meeb/tubesync:latest";
      #? the idmapped mount already belongs to app. the reset also makes every file executable
      environment.TUBESYNC_RESET_DOWNLOAD_DIR = "False";

      volumes = [
        "/etc/localtime:/etc/localtime:ro"
        "${app.dataDir}/:/config/"
        "${app.storageSources."downloads/media/youtube"}/:/downloads/"
      ];
    };
  };
}
