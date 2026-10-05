{ lib, config, ... }:
let
  cfg = config.nas;
  docker = lib.getExe' config.virtualisation.docker.package "docker";
  network = "nextcloud-aio";
  name = "${network}-mastercontainer";
  #? the one app on docker: oci-containers backend is podman, the traefik docker provider still reads these labels
  labels = {
    "traefik.enable" = "true";
    "traefik.http.routers.${name}.rule" = "Host(`aio-cloud.${config.networking.fqdn}`)";
    "traefik.http.routers.${name}.middlewares" = "authelia@file";
    "traefik.http.services.${name}-nas.loadbalancer.server.port" = "8080";
    "traefik.http.services.${name}-nas.loadbalancer.server.scheme" = "https";
    logging = "alloy";
  };
  environment = {
    #? for reverse-proxy (traefik)
    APACHE_PORT = "11000";
    APACHE_IP_BINDING = "127.0.0.1";
    #? Allows to set the host directory for Nextcloud's datadir. ⚠️⚠️⚠️ Warning: do not set or adjust this value after the initial Nextcloud installation is done! See https://github.com/nextcloud/all-in-one#how-to-change-the-default-location-of-nextclouds-datadir
    NEXTCLOUD_DATADIR = "${cfg.appdataDir}/nextcloud/";
    #?  # Allows the Nextcloud container to access the chosen directory on the host. See https://github.com/nextcloud/all-in-one#how-to-allow-the-nextcloud-container-to-access-directories-on-the-host
    NEXTCLOUD_MOUNT = "${cfg.storageDir}/";
  };
in
{
  config = lib.mkIf cfg.nextcloud.enable {
    #? route `cloud.<domain>` to the Apache container spawned by AIO on port 11000
    nas.edge.routes.nextcloud = {
      subdomain = "cloud";
      portal = {
        section = "storage";
        order = 30;
      };
      target = "http://127.0.0.1:11000";
      authelia = false;
      passHostHeader = true;
    };

    #? container name must be `nextcloud-aio-mastercontainer` or AIO refuses to start
    systemd.services.${name} = {
      after = [ "docker.service" ];
      requires = [ "docker.service" ];
      wantedBy = [ "multi-user.target" ];
      #? AIO creates its network on first login, but cron.sh drops the default bridge even without a login
      preStart = ''
        network=$(${docker} network ls --filter 'name=^${network}$' --format '{{.Scope}} {{.Driver}} {{.Internal}}')
        case "$network" in
          ("") ${docker} network create --driver bridge ${network} ;;
          ("local bridge false") ;;
          (*) printf 'unexpected ${network} network: %s\n' "$network" >&2; exit 1 ;;
        esac
        ${docker} rm --force ${name} || true
      '';
      serviceConfig = {
        Restart = "always";
        RestartSec = "10s";
        ExecStart = lib.escapeShellArgs (
          [
            docker
            "run"
            "--rm"
            "--name"
            name
            "--network"
            network
            "--init"
          ]
          ++ lib.concatLists (
            lib.mapAttrsToList (k: v: [
              "--label"
              "${k}=${v}"
            ]) labels
          )
          ++ lib.concatLists (
            lib.mapAttrsToList (k: v: [
              "--env"
              "${k}=${v}"
            ]) environment
          )
          ++ [
            #? named volume required by AIO for its built-in backup and state management
            "--volume"
            "nextcloud_aio_mastercontainer:/mnt/docker-aio-config/"
            "--volume"
            "/var/run/docker.sock:/var/run/docker.sock:ro"
            "nextcloud/all-in-one:latest"
          ]
        );
        ExecStop = "${docker} stop ${name}";
      };
    };
  };
}
