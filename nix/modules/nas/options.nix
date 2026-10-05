{
  lib,
  config,
  username,
  ...
}:
let
  inherit (lib) mkEnableOption mkOption types;
  inherit (config.networking) fqdn;
in
{
  options.nas = {
    #! verify against the real .env on the box: .env.example claims /tank/data, but the
    #! zfs datasets in hosts/NAS/disk-config.nix are /tank/apps and /tank/storage
    appdataDir = mkOption {
      type = types.str;
      default = "/tank/apps";
      description = "Root of per-service state, the compose `APPDATA_VOLUME`";
    };

    storageDir = mkOption {
      type = types.str;
      default = "/tank/storage";
      description = "Root of bulk data, the compose `STORAGE_VOLUME`";
    };

    ldap = {
      baseDn = mkOption {
        type = types.str;
        default = "dc=ogurez,dc=ipv64,dc=net";
        description = "Base DN for LDAP";
      };

      adminUser = mkOption {
        type = types.str;
        default = "admin";
        description = "Admin username for LDAP bind";
      };

      adminEmail = mkOption {
        type = types.str;
        default = "admin@${config.networking.fqdn}";
        description = "Admin email for LDAP administrator";
      };
    };

    #? the compose stack ran everything as PUID=1000 / PGID=100 (lscr.env), so keeping
    #? the same identity means no recursive chown of /tank on migration
    #? now only the owner of /tank/storage and the human: services run as their own nas.apps.<n>.user
    user = mkOption {
      type = types.str;
      default = username;
      defaultText = "the host's primary username";
      description = "Owner of nas.storageDir and of the bulk data apps share, not the account of services: each app runs as its own nas.apps.<n>.user";
    };

    group = mkOption {
      type = types.str;
      default = "users";
      description = "Group of the owner of nas.storageDir";
    };

    gpuDevices = mkOption {
      type = types.listOf types.str;
      default = [
        "/dev/dri"
        "/dev/kfd"
      ];
      description = "Host GPU device nodes for hardware acceleration (VA-API and ROCm)";
    };

    logging = {
      retentionPeriod = mkOption {
        type = types.str;
        default = "1y";
        description = "How long Loki keeps logs and how far back queries can go";
      };
    };

    lampac = {
      image = mkOption {
        type = types.str;
        default = "ghcr.io/lampac-nextgen/lampac:latest";
        description = "Container image for Lampac";
      };

      peerListenPort = mkOption {
        type = types.port;
        default = 6881;
        description = "BitTorrent peer listen port for TorrServer";
      };

      telegram = {
        enable = mkOption {
          type = types.bool;
          default = true;
          description = "Whether to enable TelegramAuth and TelegramAuthBot";
        };

        serviceDisplayName = mkOption {
          type = types.str;
          default = "Хуямпа";
          description = "Service display name displayed in the bot";
        };
      };
    };

    portal.title = mkOption {
      type = types.str;
      default = "NAS";
      description = "Title displayed in the portal header";
    };

    nextcloud.enable = mkEnableOption "the Nextcloud All-in-One mastercontainer";

    browser-node = {
      port = mkOption {
        type = types.port;
        default = 6080;
        description = "Web noVNC interface port";
      };

      mcpPort = mkOption {
        type = types.port;
        default = 8787;
        description = "MCP SSE server port";
      };
    };

    filebrowser = {
      root = mkOption {
        type = types.str;
        default = config.nas.storageDir;
        description = "Root storage directory for FileBrowser";
      };
    };

    immich = {
      hwaccelMl = mkOption {
        type = types.enum [
          "cpu"
          "rocm"
        ];
        default = "rocm";
        description = "Hardware acceleration for machine learning: cpu runs the nixpkgs unit, rocm runs the immich-ml podman container";
      };

      mediaDir = mkOption {
        type = types.str;
        default = "/tank/storage/data/media";
        description = "Path to the external media library";
      };
    };

    edge = {
      enable = mkEnableOption "the native Traefik edge reverse proxy";

      #? traefik proxies the router's web panel, which lives outside docker
      routerIp = mkOption {
        type = types.str;
        default = "192.168.0.1";
        description = "LAN address the `router` host alias resolves to inside traefik";
      };

      environmentFiles = mkOption {
        type = types.listOf types.path;
        default = [ ];
        description = "Environment files to load into Traefik (overrides default sops secret)";
      };

      routes = mkOption {
        default = { };
        type = types.attrsOf (
          types.submodule (
            { name, config, ... }:
            {
              imports = [ (import ./lib/route-options.nix { inherit lib; } name) ];
              options.app = mkOption {
                type = types.str;
                default = name;
                description = "Registry app that serves the port when the route has a different name";
              };
              options.url = mkOption {
                type = types.str;
                readOnly = true;
                default = "https://${lib.optionalString (config.subdomain != "") "${config.subdomain}."}${fqdn}";
              };
            }
          )
        );
        description = "Native services and containers routed by Traefik";
      };
    };
  };
}
