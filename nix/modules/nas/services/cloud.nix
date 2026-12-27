#? Nextcloud with Talk from nixpkgs
#? without the signaling server Talk suits calls of 2-3 people: everyone sends video to each viewer
{ config, lib, ... }:
let
  cfg = config.nas;
  app = cfg.apps.cloud;
  inherit ((import ../apps/zones.nix).trusted) gateway;
  hostName = "${app.route.subdomain}.${config.networking.fqdn}";
  turnPort = 3478;
in
{
  config = lib.mkMerge [
    {
      nas.apps = {
        postgres.enable = lib.mkIf app.enable true;

        cloud = {
          #? services.nextcloud has a fixed account name, the database role is the same
          user = "nextcloud";
          storage."." = "rw";
          ports.tcp = [ turnPort ];
          ports.udp = [ turnPort ];
          route = {
            port = 80;
            authelia = false;
            passHostHeader = true;
            portal = {
              section = "storage";
              order = 30;
              name = "Nextcloud";
              icon = "nextcloud";
            };
          };

          nspawn = {
            bindMounts = {
              "/run/postgresql".hostPath = "/run/postgresql";
              ${cfg.storageDir} = {
                hostPath = app.storageSources.".";
                isReadOnly = false;
              };
            };

            config =
              { pkgs, ... }:
              {
                services.nextcloud = {
                  enable = true;
                  #! one major version at a time
                  package = pkgs.nextcloud35;
                  inherit hostName;
                  https = true;
                  home = "/var/lib/cloud";
                  config = {
                    dbtype = "pgsql";
                    dbhost = "/run/postgresql";
                  };
                  settings = {
                    trusted_proxies = [ gateway ];
                    "overwrite.cli.url" = "https://${hostName}";
                  };
                  #? the database is already at this version, use nextcloud35Packages.apps once nixpkgs has it
                  extraApps.spreed = pkgs.fetchNextcloudApp {
                    appName = "spreed";
                    appVersion = "25.0.10";
                    url = "https://github.com/nextcloud-releases/spreed/releases/download/v25.0.10/spreed-v25.0.10.tar.gz";
                    hash = "sha256-oZC2h6z8Yi5T8dimPC1tIq8nmybjbGZkcOCz19HZXfA=";
                    license = "agpl3Plus";
                    unpack = true;
                  };
                };

                #? for those who cannot connect directly, TCP helps when UDP is blocked
                services.coturn = {
                  enable = true;
                  listening-port = turnPort;
                  realm = hostName;
                  use-auth-secret = true;
                  static-auth-secret-file = "/run/credentials/coturn.service/secret";
                  no-tls = true;
                  no-tcp-relay = true;
                  #! call guests get a TURN login too, keep them out of the home network
                  extraConfig = ''
                    denied-peer-ip=10.0.0.0-10.255.255.255
                    denied-peer-ip=172.16.0.0-172.31.255.255
                    denied-peer-ip=192.168.0.0-192.168.255.255
                    allowed-peer-ip=${app.address}
                  '';
                };
                systemd.services.coturn.serviceConfig.LoadCredential = "secret:/var/lib/cloud/turn-secret";
              };
          };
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
      systemd.services."container@cloud" = {
        wants = [ "postgresql.target" ];
        after = [ "postgresql.target" ];
      };
    })
  ];
}
