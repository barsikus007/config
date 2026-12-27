{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nas;
  logCfg = cfg.logging;
  loki = cfg.apps.loki;
  prometheus = cfg.apps.prometheus;
  grafana = cfg.apps.grafana;
  crowdsec = cfg.apps.crowdsec;
  prometheusTarget = "prometheus:${toString config.services.prometheus.port}";
  monitoringTargets =
    lib.optional loki.enable "loki:3100" ++ lib.optional prometheus.enable prometheusTarget;

  routes = lib.optionalAttrs cfg.edge.enable cfg.edge.routes;
  #? CrowdSec has no route, and sites stay open while it is down: only this probe tells
  probed =
    routes
    // lib.optionalAttrs (routes != { } && crowdsec.enable) {
      crowdsec.target = "http://crowdsec:8080/health";
    };
  target =
    name: r:
    let
      url = if r.target != null then r.target else "http://${r.app}:${toString r.port}";
    in
    ''{ name = "${name}", app = "${name}", address = "${url}", module = "app" },'';
  appStatus = "probe_http_status_code{host=${builtins.toJSON config.networking.hostName}}";
  probe = {
    prober = "http";
    timeout = "10s";
    http = {
      preferred_ip_protocol = "ip4";
      #? a redirect to the login page already proves that the app answers
      follow_redirects = false;
      tls_config.insecure_skip_verify = true;
    };
  };
in
{
  config = lib.mkMerge [
    {
      nas.apps = {
        loki = { };
        alloy = {
          enable = loki.enable || prometheus.enable;
          zone = "host";
          allow = monitoringTargets ++ lib.optional (prometheus.enable && crowdsec.enable) "crowdsec:8080";
          #? fix the socket UID but keep the upstream DynamicUser sandbox and StateDirectory
          hardening.profile = "off";
          dataDir = null;
        };
        grafana.allow = monitoringTargets;
        grafana.route = {
          subdomain = "logs";
          portal = {
            section = "monitoring";
            order = 20;
            name = "Grafana Logs";
          };
          port = config.services.grafana.settings.server.http_port;
        };
        prometheus = {
          hardening.extra.bindPaths = [ "${prometheus.dataDir}:/var/lib/prometheus" ];
          route = {
            port = config.services.prometheus.port;
            authelia = false;
          };
        };
      };
    }

    (lib.mkIf loki.enable {
      services.loki = {
        enable = true;
        inherit (loki) dataDir;
        configuration = {
          auth_enabled = false;

          server.http_listen_port = 3100;
          #? at info Loki logs several lines per query and ships them back to itself
          server.log_level = "warn";

          common = {
            instance_addr = "127.0.0.1";
            path_prefix = loki.dataDir;
            storage.filesystem = {
              chunks_directory = "${loki.dataDir}/chunks";
              rules_directory = "${loki.dataDir}/rules";
            };
            replication_factor = 1;
            ring.kvstore.store = "inmemory";
          };

          schema_config.configs = [
            {
              from = "2020-10-24";
              store = "tsdb";
              object_store = "filesystem";
              schema = "v13";
              index = {
                prefix = "index_";
                period = "24h";
              };
            }
          ];

          analytics.reporting_enabled = false;
          pattern_ingester.enabled = true;

          limits_config = {
            max_query_lookback = logCfg.retentionPeriod;
            retention_period = logCfg.retentionPeriod;
          };

          compactor = {
            working_directory = "${loki.dataDir}/compactor";
            retention_enabled = true;
            delete_request_store = "filesystem";
          };
        };
      };

      #? ensure loki is healthy before dependent services like crowdsec start
      systemd.services.loki.serviceConfig = {
        TimeoutStartSec = 150;
        ExecStartPost = pkgs.writeShellScript "loki-ready-check" ''
          for _ in $(seq 1 120); do
            if ${pkgs.curl}/bin/curl --silent --fail http://127.0.0.1:3100/ready >/dev/null 2>&1; then
              exit 0
            fi
            sleep 1
          done
          exit 1
        '';
      };

      #? the agent of the host ships its logs to loki, so it follows loki
      environment.etc."alloy/config.alloy".source = ./config.alloy;
      services.alloy.enable = true;
      systemd.services.alloy.serviceConfig = {
        UMask = "0022";
        SupplementaryGroups = [ "docker" ];
      };

    })

    (lib.mkIf prometheus.enable (import ../../alloy-client.nix))
    (lib.mkIf prometheus.enable {
      environment.etc."alloy/10-sender.alloy".text = /* alloy */ ''
        prometheus.remote_write "nas" {
          endpoint {
            url = "http://${prometheusTarget}/api/v1/write"
          }
          external_labels = {
            host = "${config.networking.hostName}",
          }
        }
      '';

      #? systemd sees only the process: probe every Traefik backend past Authelia, so its login page cannot hide a dead app
      environment.etc."alloy/20-app-probes.alloy".text = lib.mkIf (routes != { }) /* alloy */ ''
        prometheus.exporter.blackbox "apps" {
          config  = ${builtins.toJSON (builtins.toJSON { modules.app = probe; })}
          targets = [
            ${lib.concatStringsSep "\n    " (lib.mapAttrsToList target probed)}
          ]
        }

        prometheus.scrape "apps" {
          targets         = prometheus.exporter.blackbox.apps.targets
          forward_to      = [prometheus.remote_write.nas.receiver]
          scrape_interval = "1m"
          scrape_timeout  = "15s"
        }
      '';

      services.prometheus = {
        enable = true;
        stateDir = "prometheus";
        retentionTime = "2y";
        extraFlags = [
          "--web.enable-remote-write-receiver"
          "--storage.tsdb.retention.size=25GB"
        ];
        #? Prometheus reads only the first document of the file NixOS joins from `rules`
        ruleFiles = lib.optional (routes != { }) (
          (pkgs.formats.json { }).generate "nas-apps.rules" {
            groups = [
              {
                name = "nas-apps";
                interval = "30s";
                rules = [
                  {
                    #? read by the app alert and the portal. 4xx is fine: the app is alive and asks for a login
                    record = "nas_app_down";
                    expr = "max by (app) ((${appStatus} == bool 0) + (${appStatus} >= bool 500))";
                  }
                ];
              }
            ];
          }
        );
      };

    })

    (lib.mkIf grafana.enable {
      services.grafana = {
        enable = true;
        inherit (grafana) dataDir;

        settings = {
          server.http_addr = "0.0.0.0";
          server.root_url = "https://logs.${config.networking.fqdn}";
          security = {
            #? "Grafana's secret key doesn't have a default value anymore. Either hard-code the old key ("SW2YcwTIb9zpOOhoPsMm") if your setup doesn't have any secrets in the DB or use a file-provider / generate your own."
            secret_key = "SW2YcwTIb9zpOOhoPsMm";
            allow_embedding = true;
          };
          "auth.anonymous" = {
            enabled = true;
            org_role = "Admin";
          };
          analytics.check_for_plugin_updates = false;
        };

        provision.datasources.settings = {
          apiVersion = 1;
          datasources = [
            {
              name = "Loki";
              type = "loki";
              access = "proxy";
              url = "http://loki:3100";
              isDefault = true;
              editable = false;
            }
            {
              name = "Prometheus";
              type = "prometheus";
              access = "proxy";
              url = "http://${prometheusTarget}";
              isDefault = false;
              editable = false;
            }
          ];
        };
      };
    })
  ];
}
