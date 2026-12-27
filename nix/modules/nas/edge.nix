#? native Traefik edge reverse proxy, discovering Compose containers via /var/run/docker.sock
#? and natively routing migrated NixOS services via `nas.edge.routes`
{
  lib,
  pkgs,
  config,
  options,
  ...
}:
let
  cfg = config.nas;
  host = config.networking.fqdn;

  crowdsecPluginModule = "github.com/maxlerebourg/crowdsec-bouncer-traefik-plugin";
  crowdsecPlugin = pkgs.fetchFromGitHub {
    owner = "maxlerebourg";
    repo = "crowdsec-bouncer-traefik-plugin";
    tag = "v1.8.4";
    hash = "sha256-saSVmG7XOgnpTibVWuU7eWJVZdGBH2HxPnhNZM+LWoI=";
  };

  #! https://github.com/traefik/traefik/issues/13005
  #? vendor the plugin tree into plugins-local/src/... so traefik loads it offline
  pluginsFarm = pkgs.linkFarm "traefik-plugins" [
    {
      name = "src/${crowdsecPluginModule}";
      path = crowdsecPlugin;
    }
  ];

  #? build dynamic routers and services from declared `nas.edge.routes`
  nativeRouters = lib.mapAttrs (name: r: {
    #? the router returns requests to the public address of the NAS from its own LAN address: isolated guests would pass as LAN clients
    rule =
      lib.concatMapStringsSep " || "
        (h: "Host(`${h}`)${lib.optionalString r.lanOnly " && !ClientIP(`${cfg.edge.routerIp}`)"}")
        (
          (
            if r.subdomain == "" then
              [
                host
                "www.${host}"
              ]
            else
              [ "${r.subdomain}.${host}" ]
          )
          ++ map (a: "${a}.${host}") r.aliases
        );
    entryPoints = [ "webSecure" ];
    service = name;
    middlewares = lib.optional r.lanOnly "lan-only@file" ++ lib.optional r.authelia "authelia@file";
  }) cfg.edge.routes;

  nativeServices = lib.mapAttrs (_: r: {
    loadBalancer = {
      #? forward external client Host header only when explicitly requested (e.g. S3 / SigV4)
      inherit (r) passHostHeader;
      servers = [
        {
          url = if r.target != null then r.target else "http://${r.app}:${toString r.port}";
        }
      ];
    }
    // lib.optionalAttrs (r.transport != null) { serversTransport = r.transport; };
  }) cfg.edge.routes;
in
{
  config = lib.mkIf cfg.edge.enable (
    lib.mkMerge [
      (lib.optionalAttrs (options ? sops) {
        #? sops secret containing edge environment variables (HOST_EMAIL, PROVIDER_NAME, etc.)
        #? only systemd (root) reads it: EnvironmentFile and the crowdsec bouncer step
        sops.secrets."hosts/${config.system.name}/nas/edge-env" = {
          mode = "0400";
        };
      })
      {
        nas.apps.traefik = {
          enable = true;
          zone = "host";
          #? the bouncer uses LAPI without a public route
          allow = lib.optional (cfg.apps.crowdsec.enable or false) "crowdsec:8080";
          #! boundary of this change: traefik needs docker.sock, ACME and ports 80/443, its hardening is a separate change
          hardening.profile = "off";
        };

        networking.firewall.allowedTCPPorts = [
          80
          443
        ];

        #? ensure group docker exists so traefik can be in it even before docker daemon starts
        users.groups.docker = { };

        systemd.tmpfiles.rules = [
          "d ${cfg.appdataDir}/letsencrypt/ 0700 traefik traefik -"
          "z ${cfg.appdataDir}/letsencrypt/acme.json 0600 traefik traefik -"
          "L+ ${config.services.traefik.dataDir}/plugins-local - - - - ${pluginsFarm}"
        ];

        systemd.services.traefik.serviceConfig.ReadWritePaths = [
          "${cfg.appdataDir}/letsencrypt"
        ];

        services.traefik = {
          enable = true;
          group = "docker";

          environmentFiles =
            if cfg.edge.environmentFiles != [ ] then
              cfg.edge.environmentFiles
            else if options ? sops then
              [ config.sops.secrets."hosts/${config.system.name}/nas/edge-env".path ]
            else
              [ ];

          staticConfigOptions = {
            ping = { };
            log.level = "INFO";
            # log.level = "DEBUG";
            # TODO: logs: json
            # TODO: logs: exclude /apps/richdocuments/settings/fonts.json spam is from nextcloud collabora
            accessLog = { };
            api.dashboard = true;
            #? to debug SSL and enable dashboard
            # api.insecure = true;

            entryPoints = {
              traefik.address = "${config.nas.apps.traefik.address}:8080";

              web = {
                address = ":80";
                http.redirections.entryPoint = {
                  to = "webSecure";
                  scheme = "https";
                  permanent = true;
                };
              };
              webSecure = {
                asDefault = true;
                address = ":443";
                http = {
                  tls = {
                    certResolver = "ddnsResolver";
                    domains = [
                      {
                        main = "${host}";
                        sans = [ "*.${host}" ];
                      }
                    ];
                  };
                  middlewares = [
                    "crowdsec@file"
                    "secure-headers@file"
                    "gzip@file"
                  ];
                };
              };
            };

            certificatesResolvers.ddnsResolver.acme = {
              email = "\${HOST_EMAIL}";
              dnsChallenge.provider = "\${PROVIDER_NAME}";
              #! duckdns long propagation fix https://www.reddit.com/r/Traefik/comments/149dplx/traefik_duckdns_dns_challenge_problem/
              # dnsChallenge.disablePropagationCheck = true;
              #? to debug SSL
              # caServer = "https://acme-staging-v02.api.letsencrypt.org/directory";
              storage = "${cfg.appdataDir}/letsencrypt/acme.json";
            };

            #? allow nextcloud-aio-mastercontainer to work
            serversTransport.insecureSkipVerify = true;

            providers.docker = {
              exposedByDefault = false;
              endpoint = "unix:///var/run/docker.sock";
            };
            #? localPlugins: source vendored into /plugins-local
            #? (was experimental.plugins.* which downloads from plugins.traefik.io on every start)
            experimental.localPlugins.crowdsec-bouncer.moduleName = crowdsecPluginModule;
          };

          dynamicConfigOptions = {
            http = {
              #? custom transport for large file transfers (Immich, Nextcloud, etc.)
              serversTransports.long-timeout = {
                forwardingTimeouts = {
                  readTimeout = "600s";
                  writeTimeout = "600s";
                };
              };

              middlewares = {
                lan-only.ipAllowList.sourceRange = [
                  "10.0.0.0/8"
                  "172.16.0.0/12"
                  "192.168.0.0/16"
                ];

                authelia.forwardAuth = {
                  address = "http://authelia:9091/api/verify?rd=https://auth.${host}";
                  trustForwardHeader = true;
                  authResponseHeaders = [
                    "Remote-User"
                    "Remote-Groups"
                    "Remote-Name"
                    "Remote-Email"
                  ];
                };

                secure-headers.headers = {
                  stsSeconds = 31536000; # 1y
                  contentTypeNosniff = true;
                  #! keep on a single line: a trailing newline makes the value invalid and Go silently drops the header on HTTP/2
                  contentSecurityPolicy = "frame-ancestors 'self' https://${host} https://www.${host}";
                  referrerPolicy = "same-origin";
                };

                gzip.compress = { };

                crowdsec.plugin.crowdsec-bouncer = {
                  enabled = true;
                  crowdseclapikey = ''{{ env "BOUNCER_KEY_TRAEFIK" }}'';
                  crowdseclapihost = "crowdsec:8080";
                  #? without CrowdSec keep enforcing the bans fetched so far and let everyone else in
                  crowdsecMode = "stream";
                  updateMaxFailure = -1;
                };
              };

              routers = nativeRouters // {
                api = {
                  rule = "Host(`traefik.${host}`)";
                  entryPoints = [ "webSecure" ];
                  service = "api@internal";
                  tls.certResolver = "ddnsResolver";
                  middlewares = [ "authelia@file" ];
                };

                router-web-panel = {
                  rule = "Host(`router.${host}`)";
                  entryPoints = [ "webSecure" ];
                  service = "router-web-panel";
                  middlewares = [ "authelia@file" ];
                };
              };

              services = nativeServices // {
                router-web-panel.loadBalancer.servers = [
                  { url = "http://${cfg.edge.routerIp}"; }
                ];
              };
            };
          };
        };
      }
    ]
  );
}
