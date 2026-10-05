{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.nas;
  app = cfg.apps.transmission;
  settings = config.services.transmission.settings;

  transmissionic = pkgs.fetchzip {
    url = "https://github.com/6c65726f79/Transmissionic/releases/download/v1.8.0/Transmissionic-webui-v1.8.0.zip";
    hash = "sha256-9e68krz+xbKpng4WZyiol9oHBNZZ9T45HY4Zc4VTpAg=";
  };
in
{
  config = lib.mkMerge [
    {
      nas.apps.transmission = {
        storage."downloads" = "rw";
        hardening.extra.bindPaths = [
          "${app.dataDir}/.config/transmission-daemon"
          #? resume files since the docker days point at /downloads
          "${app.storageSources.downloads}:/downloads"
          "/run"
        ];
        ports = {
          tcp = [ settings.peer-port ];
          udp = [ settings.peer-port ];
        };
        route = {
          subdomain = "torrent";
          portal = {
            section = "media";
            order = 20;
          };
          port = settings.rpc-port;
        };
      };
    }
    (lib.mkIf app.enable {
      #? the unit binds it, a missing source stops the start
      systemd.tmpfiles.rules = [
        "d ${app.dataDir}/.config/transmission-daemon 0750 ${app.user} ${app.group} -"
      ];

      services.transmission = {
        enable = true;
        inherit (app) user group;

        home = app.dataDir;
        webHome = transmissionic;

        settings = {
          rpc-bind-address = "0.0.0.0";
          rpc-whitelist-enabled = false;
          rpc-host-whitelist-enabled = false;

          speed-limit-up = 1250; # 10 Mbit/s
          speed-limit-up-enabled = true;

          download-dir = "${cfg.storageDir}/downloads/complete";
          incomplete-dir = "${cfg.storageDir}/downloads/incomplete";
          watch-dir = "${cfg.storageDir}/downloads/torrents";
          watch-dir-enabled = true;
        };
      };
    })
  ];
}
