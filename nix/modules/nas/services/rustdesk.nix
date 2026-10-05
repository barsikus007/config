{ lib, config, ... }:
let
  cfg = config.nas;
  app = cfg.apps.rustdesk;
in
{
  config = lib.mkMerge [
    {
      nas.apps.rustdesk = {
        zone = "host";
        units = [
          "rustdesk-signal"
          "rustdesk-relay"
        ];
        #? the upstream module already sandboxes both units (DynamicUser, Private*, Protect*)
        hardening.profile = "off";
      };
    }
    (lib.mkIf app.enable {
      services.rustdesk-server = {
        enable = true;
        openFirewall = true;
        signal.relayHosts = [ config.networking.fqdn ];
        #? unlike hbbs, hbbr needs an explicit "_" to require the existing server key
        relay.extraArgs = [
          "--key"
          "_"
        ];
      };

      systemd.services.rustdesk-signal.serviceConfig.BindPaths = [
        "${app.dataDir}:/var/lib/rustdesk"
      ];

      systemd.services.rustdesk-relay.serviceConfig.BindPaths = [
        "${app.dataDir}:/var/lib/rustdesk"
      ];
    })
  ];
}
