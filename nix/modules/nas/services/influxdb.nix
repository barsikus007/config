#? shared InfluxDB 2 of the NAS: scrutiny keeps its own organization in it
{ config, ... }:
let
  cfg = config.nas;
  app = cfg.apps.influxdb;
in
{
  nas.apps.influxdb = {
    #? existing data, the path does not change
    dataDir = "${cfg.appdataDir}/influxdb2";
    #? the image runs as influxdb (1000)
    containerUid = 1000;
    container = {
      #? 2.8.0 is in use, nixpkgs has 2.7.12 and a downgrade of live data is forbidden
      image = "influxdb:2.8.0";
      user = "1000:1000";
      environment = {
        INFLUXD_UI_DISABLED = "true";
        INFLUXD_METRICS_DISABLED = "true";
        INFLUXD_PPROF_DISABLED = "true";
      };
      volumes = [
        "${app.dataDir}/data/:/var/lib/influxdb2/"
        "${app.dataDir}/config/:/etc/influxdb2/"
      ];
    };
  };
}
