#? PostgreSQL shared by the apps: each gets a role named after its account and logs in through the socket without a password
{ config, lib, ... }:
let
  app = config.nas.apps.postgres;
in
{
  config = lib.mkMerge [
    { nas.apps.postgres.units = [ "postgresql" ]; }

    (lib.mkIf app.enable {
      services.postgresql = {
        enable = true;
        dataDir = "${app.dataDir}/${config.services.postgresql.package.psqlSchema}";
        #? every TubeSync process keeps its own pool of 3 to 10 connections
        settings.max_connections = 200;
      };
      #? containers mount the socket directory: recreated on a restart, it would leave them with a dead mount
      systemd.services.postgresql.serviceConfig.RuntimeDirectoryPreserve = "yes";
    })
  ];
}
