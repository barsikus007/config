{ pkgs, config, ... }:
let
  cfg = config.nas;
  app = cfg.apps.quartz;
  version = "5.5.0";
  quartz = pkgs.fetchurl {
    name = "quartz-${version}.tar.gz";
    url = "https://github.com/jackyzha0/quartz/archive/refs/tags/v${version}.tar.gz";
    hash = "sha256-FlyBw11OycOhY8zOGq2neo4PI5qOtJykbY3I8186fEg=";
  };
  site = pkgs.writeText "quartz.config.yaml" /* yaml */ ''
    extends: default
    configuration:
      baseUrl: ${app.route.subdomain}.${config.networking.fqdn}
    plugins:
      - source: "@quartz-community/created-modified-date"
        options:
          priority: [frontmatter, filesystem]
  '';
in
{
  config.nas.apps.quartz = {
    route = {
      subdomain = "notes";
      portal = {
        section = "storage";
        order = 40;
        name = "Notes";
      };
      port = 80;
      authelia = false;
    };
    #? the group users to read the vault; the container sees it at /vault
    storage."sync/notes/public" = "ro";

    #? skip bootstrap.sh: Nix supplies the release and config
    postPatch = ''
      cd /usr/src/app/quartz/
      tar --extract --gzip --file=/run/quartz.tar.gz --strip-components=1
      npm ci --ignore-scripts --prefer-offline --no-audit --no-fund
      /usr/src/app/scripts/build-quartz.sh
      if [ "$AUTO_REBUILD" = true ]; then
        /usr/src/app/scripts/watch-and-build-quartz.sh &
      fi
    '';
    container = {
      image = "docker.io/shommey/dockerized-quartz:latest";
      cmd = [
        "nginx"
        "-g"
        "daemon off;"
      ];

      environment = {
        CI = "true";
        BUILD_UPDATE_DELAY = "120"; # 300
        AUTO_REBUILD = "true"; # false
      };

      volumes = [
        "${cfg.storageDir}/sync/notes/public/:/vault/:ro"
        "${quartz}:/run/quartz.tar.gz:ro"
        "${site}:/usr/src/app/quartz/quartz.config.yaml:ro"
        "${app.dataDir}/npm/:/root/.npm/"
      ];
    };
  };
}
