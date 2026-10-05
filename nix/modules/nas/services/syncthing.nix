#? first service off the compose stack
#?
#? the container ran on the shared docker bridge, which handed it a 172.18.x address;
#? Syncthing decides LAN vs WAN by comparing the local and remote subnets, so every
#? actually-local peer came out as `connection.lan=false`. running in the host netns
#? fixes that, and the confinement docker used to provide comes from ../lib/hardening.nix
{ lib, config, ... }:
let
  cfg = config.nas;
  app = cfg.apps.syncthing;

  #? same directories the container had bind-mounted, so config.xml, cert.pem, key.pem
  #? and the sqlite database are picked up as they are and the device ID survives
  configDir = app.dataDir;
  dataDir = "${cfg.storageDir}/sync";

  guiPort = 8384;
in
{
  config = lib.mkMerge [
    {
      nas.apps.syncthing = {
        zone = "host";
        #? syncthing-init calls the local REST API
        allowUsers.${app.user} = [ guiPort ];
        storage."sync" = "rw";
        hardening = {
          profile = "strict";
          extra = {
            bindTcp = [
              guiPort
              22000
            ];
            #! udp cannot be pinned to the two listening ports: quic-go binds a fresh
            #! ephemeral socket for every outgoing dial, so denying port 0 would kill all
            #! QUIC connections. privileged ports stay blocked, which is the part that matters
            bindUdp = [ "1024-65535" ];
          };
        };
        route = {
          subdomain = "sync";
          portal = {
            section = "storage";
            order = 20;
          };
          port = guiPort;
        };
      };
    }
    (lib.mkIf app.enable {
      services.syncthing = {
        enable = true;
        inherit (app) user group;

        inherit configDir dataDir;
        databaseDir = configDir;

        #? strictly on the app loopback IP: native Traefik proxies it by hostname `http://syncthing:8384`
        guiAddress = "${app.address}:${toString guiPort}";

        #? matches the ports compose published: 22000/tcp+udp transfers, 21027/udp discovery
        openDefaultPorts = true;

        #! syncthing-init patches the GUI after startup without replacing the API key
        #! keep overrideDevices and overrideFolders off to preserve the existing configuration
        #? allow reverse proxy Host header so Traefik can proxy it without 403
        settings.gui.insecureSkipHostCheck = true;
        overrideDevices = false;
        overrideFolders = false;
      };

      #! upstream makes the account home the data dir (createHome, 0700): every activation would take /tank/storage/sync away from its owner
      users.users.${app.user} = {
        home = lib.mkForce app.dataDir;
        createHome = lib.mkForce false;
      };
    })
  ];
}
