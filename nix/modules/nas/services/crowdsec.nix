#? native CrowdSec security engine
{
  lib,
  pkgs,
  config,
  options,
  ...
}:
let
  cfg = config.nas;
  app = cfg.apps.crowdsec;
in
{
  config = lib.mkMerge [
    {
      nas.apps.crowdsec = {
        allow = [ "loki:3100" ];
        #? the module's own sandbox writes to its config tree too (hub, plugins), keep that open
        hardening.extra.readWritePaths = [
          app.dataDir
          "/etc/crowdsec"
        ];
      };
    }
    (lib.mkIf app.enable {
      #? enter the app network namespace first: cscli uses the local API and metrics endpoints
      # sudo nas sh crowdsec
      # cscli metrics show
      # cscli alerts list
      # cscli decisions list
      #? for a false positive, check the source IP and remove only the matching decision
      # cscli decisions list --ip <ip>
      # cscli decisions delete --id <id>
      services.crowdsec = {
        enable = true;

        # ? https://app.crowdsec.net/hub/author/crowdsecurity/collections/smb
        # ? https://app.crowdsec.net/hub/author/crowdsecurity/collections/nextcloud
        # ? timokoessler/gitlab gauth-fr/immich
        hub.collections = [
          #? linux includes sshd and syslog-logs (sets program and message for non-syslog input)
          #? its s02 parsers also match auth logs, not just HTTP access and error logs
          "crowdsecurity/linux"
          "crowdsecurity/http-dos"
          "crowdsecurity/traefik"
          "LePresidente/authelia"
          "LePresidente/jellyfin"
        ];
        #? match the Docker image: skip private IPv4 and loopback addresses
        hub.parsers = [ "crowdsecurity/whitelists" ];

        settings = {
          #? keep alerts for false positives without banning clients or removing collection members
          simulation = {
            simulation = false;
            exclusions = [
              "crowdsecurity/http-crawl-non_statics"
              "crowdsecurity/http-probing"
            ];
          };

          #? Alloy sends the journal MESSAGE to Loki without a syslog header, so labels.type names the program
          acquisitions = [
            {
              source = "loki";
              url = "http://loki:3100/";
              query = ''{service_name="traefik"}'';
              labels.type = "traefik";
            }
            {
              source = "loki";
              url = "http://loki:3100/";
              query = ''{service_name="authelia"}'';
              labels.type = "authelia";
            }
            {
              source = "loki";
              url = "http://loki:3100/";
              query = ''{service_name="jellyfin"}'';
              labels.type = "jellyfin";
            }
            {
              source = "loki";
              url = "http://loki:3100/";
              query = ''{service_name="sshd"}'';
              labels.type = "sshd";
            }
          ];

          config = {
            config_paths.data_dir = app.dataDir;
            api.server = {
              enable = true;
              listen_uri = "0.0.0.0:8080";
            };
          };
        };
      };

      #? persist crowdsec database on /tank/apps/crowdsec
      systemd.services.crowdsec = {
        after = [ "loki.service" ];
        wants = [ "loki.service" ];
        serviceConfig = {
          Restart = lib.mkForce "on-failure";
          RestartSec = lib.mkForce 10;
        };
      };

      #? auto-register traefik bouncer using BOUNCER_KEY_TRAEFIK from the root-only sops secret:
      #? the `+` step reads it as root, cscli itself runs as the app account to keep the database ownership
      systemd.services.crowdsec.serviceConfig.ExecStartPost =
        lib.mkIf (options ? sops)
          "+${pkgs.writeShellScript "crowdsec-register-bouncer" ''
            key=$(${lib.getExe pkgs.gnused} --silent 's/^BOUNCER_KEY_TRAEFIK=\(.*\)/\1/p' ${
              config.sops.secrets."hosts/${config.system.name}/nas/edge-env".path
            })
            [ -n "$key" ] || exit 0
            cscli() {
              ${lib.getExe' pkgs.util-linux "setpriv"} --reuid=${app.user} --regid=${app.group} --init-groups \
                ${lib.getExe' config.services.crowdsec.package "cscli"} "$@"
            }
            if ! cscli bouncers list --output json 2>/dev/null | ${lib.getExe pkgs.gnugrep} --quiet "traefik-bouncer"; then
              cscli bouncers add traefik-bouncer --key "$key" || true
            fi
          ''}";
    })
  ];
}
