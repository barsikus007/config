#? native OmniRoute AI gateway
{ lib, config, ... }:
let
  cfg = config.nas;
  app = cfg.apps.omniroute;
in
{
  config = lib.mkMerge [
    {
      nas.apps.omniroute = {
        ports.tcp = [ 20128 ];
        allowUsers.${cfg.user} = [ 20128 ];
        #? Node runtime
        hardening.jit = true;
        hardening.extra.bindPaths = [ "${app.dataDir}:/var/lib/omniroute" ];
      };
    }
    (lib.mkIf app.enable {
      services.omniroute = {
        enable = true;
        settings = {
          REQUIRE_API_KEY = true;
          DB_HEALTHCHECK_STARTUP_DEFERRED_ENABLED = true;
        };
      };
    })
  ];
}
