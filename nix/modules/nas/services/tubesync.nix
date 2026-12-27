{ config, lib, ... }:
let
  app = config.nas.apps.tubesync;
in
{
  config = lib.mkMerge [
    {
      nas.apps.postgres.enable = lib.mkIf app.enable true;

      nas.apps.tubesync = {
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
          environment = {
            #? the idmapped mount already belongs to app. the reset also makes every file executable
            TUBESYNC_RESET_DOWNLOAD_DIR = "False";
            #? TubeSync cannot parse a socket path in the URL, libpq takes it from PGHOST when the host is empty
            DATABASE_CONNECTION = "postgresql://${app.user}:@/${app.user}";
            PGHOST = "/run/postgresql";
          };

          volumes = [
            "/etc/localtime:/etc/localtime:ro"
            "/run/postgresql/:/run/postgresql/"
            "${app.dataDir}/:/config/"
            "${app.storageSources."downloads/media/youtube"}/:/downloads/"
          ];
        };
      };
    }

    (lib.mkIf app.enable {
      services.postgresql = {
        ensureDatabases = [ app.user ];
        ensureUsers = [
          {
            name = app.user;
            ensureDBOwnership = true;
          }
        ];
      };
      systemd.services.podman-tubesync = {
        wants = [ "postgresql.target" ];
        after = [ "postgresql.target" ];
      };
    })
  ];
}
