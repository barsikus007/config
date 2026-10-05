#? glances and scrutiny as registry apps, scrutiny is a tenant of the shared InfluxDB
{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.nas;
  glances = cfg.apps.glances;
  scrutiny = cfg.apps.scrutiny;
  scrutinyPort = config.services.scrutiny.settings.web.listen.port;
  influxEnv = "${scrutiny.dataDir}/influx.env";
  influx = config.services.scrutiny.settings.web.influxdb;
in
{
  config = lib.mkMerge [
    {
      nas.apps = {
        glances = {
          #? Glances reads interface counters from its own network namespace
          zone = "host";
          dataDir = null;
          route = {
            subdomain = "control";
            portal = {
              section = "monitoring";
              order = 30;
            };
            inherit (config.services.glances) port;
          };
          #? a monitor must see the processes of the whole host, the sandbox of the profile hides them
          hardening.profile = "off";
        };
        scrutiny = {
          allow = [ "influxdb:${toString influx.port}" ];
          #? scrutiny-collector reads the disks as root on the host
          allowUsers.root = [ scrutinyPort ];
          route = {
            subdomain = "smart-control";
            portal = {
              section = "monitoring";
              order = 40;
            };
            port = scrutinyPort;
          };
          hardening.extra.bindPaths = [ "${scrutiny.dataDir}/config:/var/lib/scrutiny" ];
        };
        influxdb.enable = lib.mkIf scrutiny.enable (lib.mkDefault true);
      };
      services.glances = lib.mkIf glances.enable {
        enable = true;
        extraArgs = [
          "--webserver"
          "--bind"
          glances.address
          "--disable-autodiscover"
        ];
      };
    }

    (lib.mkIf scrutiny.enable {
      services.scrutiny = {
        enable = true;
        #? the host services.influxdb2 stays free: scrutiny keeps an organization in the shared nas.apps.influxdb
        influxdb.enable = false;
        settings.web.influxdb = {
          host = "influxdb";
          org = "scrutiny";
          bucket = "metrics";
        };
        #? the collector runs on the host to reach the physical disks
        collector.settings = {
          api.endpoint = "http://scrutiny:${toString scrutinyPort}";
          host.id = config.networking.hostName;
        };
      };

      #? give Scrutiny a separate InfluxDB token: read the scrutiny org, read/write its buckets and tasks
      #! restore metrics, metrics_weekly, metrics_monthly, metrics_yearly and the three aggregation tasks, not the whole instance
      #? install influx.env only after restoring the SMART buckets
      systemd.services.scrutiny-collector.unitConfig.ConditionFileNotEmpty = influxEnv;
      systemd.services.scrutiny = {
        unitConfig.ConditionFileNotEmpty = influxEnv;
        after = [ "podman-influxdb.service" ];
        wants = [ "podman-influxdb.service" ];
        #? the unit starts before influxdb listens and exits on refused connection: retry slowly, never give up
        startLimitIntervalSec = 0;
        preStart = lib.mkBefore ''
          test -n "''${SCRUTINY_WEB_INFLUXDB_TOKEN:-}"
          ${lib.getExe pkgs.curl} --disable --fail --silent --show-error --noproxy '*' \
            --max-time 2 --retry 30 --retry-connrefused --retry-delay 1 --retry-max-time 40 \
            --output /dev/null http://${influx.host}:${toString influx.port}/health
        '';
        serviceConfig = {
          RestartSec = "5s";
          #? SCRUTINY_WEB_INFLUXDB_TOKEN=..., the env wins over the yaml
          EnvironmentFile = influxEnv;
        };
      };

      systemd.tmpfiles.rules = [
        "d ${scrutiny.dataDir}/config 0750 ${scrutiny.user} ${scrutiny.group} -"
      ];
    })
  ];
}
