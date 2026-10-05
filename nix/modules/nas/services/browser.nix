#? Chromium for the owner: arbitrary sites, so it lives in the untrusted zone
{ lib, config, ... }:
let
  app = config.nas.apps.browser;
  inherit (config.time) timeZone;
in
{
  config.nas.apps.browser = {
    zone = "untrusted";
    #? PUID/PGID of the image
    containerUid = 1000;
    containerGid = 100;
    hardening.gpu = true;
    route = {
      portal = {
        section = "dev";
        order = 35;
        icon = "chromium";
      };
      port = 3000;
    };
    container = {
      image = "lscr.io/linuxserver/chromium:latest";
      environment = {
        PUID = "1000";
        PGID = "100";
      }
      // lib.optionalAttrs (timeZone != null) { TZ = timeZone; };
      extraOptions = [ "--shm-size=1g" ];
      volumes = [
        "${app.dataDir}/:/config/"
        "/etc/localtime:/etc/localtime:ro"
      ];
    };
  };
}
