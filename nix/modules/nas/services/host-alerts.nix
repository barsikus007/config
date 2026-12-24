{ lib, config, ... }:
let
  cfg = config.nas.logging.hostAlerts;
  datasourceUid = "infra-host-health-prometheus";
  receiver = "infra-host-health-telegram";
  selector = host: "node_systemd_system_running{host=${builtins.toJSON host}}";
  healthRule = host: {
    record = "infra_host_health_status";
    labels = { inherit host; };
    expr = ''
      max(
        (${selector host} == bool 0)
        or (2 * absent_over_time(${selector host}[3m]))
        or vector(0)
      )
    '';
  };
  hostAlert = host: {
    uid = "infra-host-health-${builtins.substring 0 16 (builtins.hashString "sha256" host)}";
    title = "${host}: host health";
    expr = ''
      infra_host_health_status{host=${builtins.toJSON host}}
    '';
    labels = {
      inherit host;
      severity = "critical";
    };
    annotations = {
      summary = "${host}: check host health";
      description = "1 = systemd state is not running. 2 = no systemd health metric for more than 3 minutes. check SSH on ports 2222/22220 and the systemd journal";
    };
  };
  poolOf = mountpoint: lib.head (lib.splitString "/" config.fileSystems.${mountpoint}.device);
  zfsAlerts =
    mountpoint: minFreeGiB:
    let
      host = config.networking.hostName;
      zpool = poolOf mountpoint;
      labels = { inherit host zpool; };
    in
    [
      {
        uid = "nas-zfs-health-${zpool}";
        title = "${host}: ${zpool} health";
        labels = labels // {
          severity = "critical";
        };
        #? missing pool while Alloy is still reporting, not a second host outage alert
        #? the collector drops all ZFS metrics while memory_available_bytes is negative, bridge such gaps
        expr = ''
          1 - (
            max(last_over_time(node_zfs_zpool_state{host="${host}",zpool="${zpool}",state="online"}[10m]))
            or 0 * max(${selector host})
          )
        '';
        annotations = {
          summary = "${zpool}: ZFS health";
          description = "pool is not ONLINE or its state metric is missing, check zpool status ${zpool}";
        };
      }
      {
        uid = "nas-zfs-space-${zpool}";
        title = "${host}: ${zpool} free space";
        labels = labels // {
          severity = "warning";
        };
        for = "5m";
        expr = ''
          min(node_filesystem_avail_bytes{host="${host}",fstype="zfs",mountpoint=${builtins.toJSON mountpoint}})
            < bool ${toString minFreeGiB} * 1024^3
        '';
        annotations = {
          summary = "${zpool}: free space";
          description = "less than ${toString minFreeGiB} GiB available on ${mountpoint}";
        };
      }
    ];
  appAlert =
    let
      host = config.networking.hostName;
    in
    {
      uid = "nas-app-health";
      title = "${host}: app health";
      labels = {
        inherit host;
        severity = "warning";
      };
      for = "5m";
      #? one alert per app label, see the recording rule in ./logging.nix
      expr = "nas_app_down";
      noDataState = "KeepLast";
      annotations = {
        summary = "{{ .Labels.app }}: app health";
        description = "no answer or HTTP 5xx for more than 5 minutes, check nas logs {{ .Labels.app }}";
      };
    };
  alertRule = rule: {
    inherit (rule)
      uid
      title
      labels
      annotations
      ;
    condition = "C";
    for = rule.for or "1m";
    noDataState = rule.noDataState or (if rule.labels ? zpool then "KeepLast" else "Alerting");
    execErrState = "Alerting";
    notification_settings = {
      inherit receiver;
      group_by = [
        "grafana_folder"
        "alertname"
        "host"
      ];
      group_wait = "30s";
      group_interval = "5m";
      repeat_interval = "4h";
    };
    data = [
      {
        refId = "A";
        inherit datasourceUid;
        relativeTimeRange = {
          from = 300;
          to = 0;
        };
        model = {
          refId = "A";
          inherit (rule) expr;
          instant = true;
          range = false;
          editorMode = "code";
          intervalMs = 1000;
          maxDataPoints = 43200;
        };
      }
      {
        refId = "B";
        datasourceUid = "__expr__";
        relativeTimeRange = {
          from = 0;
          to = 0;
        };
        model = {
          refId = "B";
          type = "reduce";
          expression = "A";
          reducer = "last";
        };
      }
      {
        refId = "C";
        datasourceUid = "__expr__";
        relativeTimeRange = {
          from = 0;
          to = 0;
        };
        model = {
          refId = "C";
          type = "threshold";
          expression = "B";
          conditions = [
            {
              type = "query";
              evaluator = {
                type = "gt";
                params = [ 0 ];
              };
              operator = {
                type = "and";
              };
              query = {
                params = [ "C" ];
              };
              reducer = {
                type = "last";
                params = [ ];
              };
            }
          ];
        };
      }
    ];
  };
in
{
  options.nas.logging.hostAlerts = {
    enable = lib.mkEnableOption "host health alerts in Telegram";
    hosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Expected host labels from Alloy remote_write";
    };
    zfsMinFreeGiB = lib.mkOption {
      type = lib.types.attrsOf lib.types.ints.positive;
      default = { };
      description = "Minimum available GiB per local ZFS pool, keyed by one mount without a quota per pool";
    };
    telegramEnvironmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Runtime environment file with HOST_ALERTS_TELEGRAM_BOT_TOKEN and HOST_ALERTS_TELEGRAM_CHAT_ID";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.nas.apps.prometheus.enable && config.nas.apps.grafana.enable;
        message = "nas.logging.hostAlerts requires Prometheus and Grafana";
      }
      {
        assertion =
          let
            mounts = lib.attrNames cfg.zfsMinFreeGiB;
            pools = map poolOf mounts;
          in
          lib.all (m: (config.fileSystems.${m}.fsType or null) == "zfs") mounts && lib.unique pools == pools;
        message = "nas.logging.hostAlerts.zfsMinFreeGiB expects one ZFS mount per monitored pool";
      }
      {
        assertion = cfg.hosts != [ ] && lib.unique cfg.hosts == cfg.hosts;
        message = "nas.logging.hostAlerts.hosts must contain unique host labels";
      }
      {
        assertion = cfg.telegramEnvironmentFile != null && lib.hasPrefix "/" cfg.telegramEnvironmentFile;
        message = "nas.logging.hostAlerts.telegramEnvironmentFile must be an absolute runtime path";
      }
    ];

    services.prometheus.rules = [
      (builtins.toJSON {
        groups = [
          {
            name = "infra-host-health";
            interval = "30s";
            rules = map healthRule cfg.hosts;
          }
        ];
      })
    ];

    systemd.services.grafana.serviceConfig.EnvironmentFile = lib.optional (
      cfg.telegramEnvironmentFile != null
    ) cfg.telegramEnvironmentFile;

    services.grafana.provision = {
      enable = true;
      #? keep alert references independent of existing dashboard datasource UIDs
      datasources.settings.datasources = [
        {
          name = "Prometheus host health";
          uid = datasourceUid;
          type = "prometheus";
          access = "proxy";
          url = "http://prometheus:${toString config.services.prometheus.port}";
          editable = false;
        }
      ];
      alerting = {
        rules.settings = {
          apiVersion = 1;
          groups = [
            {
              orgId = 1;
              name = "infra-host-health";
              folder = "infra-managed";
              interval = "30s";
              rules = map alertRule (
                map hostAlert cfg.hosts
                ++ [ appAlert ]
                ++ lib.concatLists (lib.mapAttrsToList zfsAlerts cfg.zfsMinFreeGiB)
              );
            }
          ];
        };
        contactPoints.settings = {
          apiVersion = 1;
          contactPoints = [
            {
              orgId = 1;
              name = receiver;
              receivers = [
                {
                  uid = receiver;
                  type = "telegram";
                  disableResolveMessage = false;
                  settings = {
                    bottoken = "$HOST_ALERTS_TELEGRAM_BOT_TOKEN";
                    chatid = "$HOST_ALERTS_TELEGRAM_CHAT_ID";
                    parse_mode = "HTML";
                    message = ''
                      {{ if eq .Status "firing" }}<b>FIRING</b>{{ else }}<b>RESOLVED</b>{{ end }}
                      {{ range .Alerts }}
                      <b>host:</b> <code>{{ .Labels.host | html }}</code>
                      {{ if or .Labels.zpool .Labels.app }}{{ .Annotations.summary | html }}: {{ if eq .Status "resolved" }}recovered
                      {{ else if eq (index .Values "B") 1.0 }}{{ .Annotations.description | html }}
                      {{ else }}query failed
                      {{ end -}}
                      {{ else if eq .Status "resolved" }}host health recovered
                      {{ else if eq (index .Values "B") 2.0 }}no systemd health metrics for more than 3 minutes
                      {{ else if eq (index .Values "B") 1.0 }}systemd is not in the running state
                      {{ else }}host health query failed
                      {{ end }}
                      <a href="{{ .GeneratorURL | html }}">details</a>{{ if .SilenceURL }} | <a href="{{ .SilenceURL | html }}">silence</a>{{ end }}
                      {{ end }}
                    '';
                  };
                }
              ];
            }
          ];
        };
      };
    };
  };
}
