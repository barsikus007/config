#? native Authelia authentication server and Valkey session store on isolated loopback IP
{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.nas;
  app = cfg.apps.authelia;
in
{
  config = lib.mkMerge [
    {
      nas.apps.authelia = {
        allow = [ "lldap:3890" ];
        units = [
          "authelia-main"
          "redis-authelia"
        ];
        secrets = [ "lldap/admin-password" ];
        route = {
          subdomain = "auth";
          portal = {
            section = "monitoring";
            order = 60;
          };
          port = 9091;
          authelia = false;
        };
      };
    }
    (lib.mkIf app.enable {
      #? Valkey session backend (Redis drop-in) for Authelia
      services.redis = {
        package = pkgs.valkey;
        servers.authelia = {
          enable = true;
          port = 6379;
          #? enable AOF + RDB so sessions survive container/host restarts
          appendOnly = true;
          save = [
            [
              60
              1
            ]
          ];
          inherit (app) user group;
          #? persist session data across reboots on ephemeral root
          settings.dir = lib.mkForce "${app.dataDir}/redis";
        };
      };

      systemd.tmpfiles.rules = [ "d ${app.dataDir}/redis 0700 ${app.user} ${app.group} -" ];

      #? native Authelia instance
      services.authelia.instances.main = {
        enable = true;
        secrets.manual = true;
        inherit (app) user group;

        environmentVariables = {
          X_AUTHELIA_CONFIG_FILTERS = "template";
        };

        settings = {
          theme = "auto";
          #? binds only to authelia's dedicated loopback IP: port 9091 on other IPs remains completely free
          server.address = "tcp://${app.address}:9091";
          log.level = "info";

          identity_validation.reset_password.jwt_secret = ''{{ env "AUTHELIA_IDENTITY_VALIDATION_RESET_PASSWORD_JWT_SECRET" | default (env "AUTHELIA_SECRET") }}'';

          authentication_backend = {
            password_reset.disable = false;
            refresh_interval = "1m";
            ldap = {
              implementation = "custom";
              address = "ldap://lldap:3890";
              timeout = "5s";
              start_tls = false;
              base_dn = cfg.ldap.baseDn;
              additional_users_dn = "ou=people";
              #? to allow sign in both with username and email, one can use a filter like
              users_filter = "(&(|({username_attribute}={input})({mail_attribute}={input}))(objectClass=person))";
              additional_groups_dn = "ou=groups";
              groups_filter = "(member={dn})";
              user = "uid=${cfg.ldap.adminUser},ou=people,${cfg.ldap.baseDn}";
              attributes = {
                username = "uid";
                mail = "mail";
                group_name = "cn";
                display_name = "displayName";
              };
            };
          };

          access_control.default_policy = "two_factor";

          regulation = {
            max_retries = 3;
            find_time = "2m";
            ban_time = "5m";
          };

          password_policy.zxcvbn = {
            enabled = true;
            min_score = 3;
          };

          session = {
            secret = ''{{ env "AUTHELIA_SESSION_SECRET" | default (env "AUTHELIA_SECRET") }}'';
            cookies = [
              {
                domain = config.networking.fqdn;
                authelia_url = "https://auth.${config.networking.fqdn}";
                default_redirection_url = "https://${config.networking.fqdn}";
              }
            ];
            redis = {
              host = "127.0.0.1";
              port = 6379;
            };
          };

          storage = {
            encryption_key = ''{{ env "AUTHELIA_STORAGE_ENCRYPTION_KEY" | default (env "AUTHELIA_SECRET") }}'';
            local.path = "${app.dataDir}/db.sqlite3";
          };

          notifier.filesystem.filename = "${app.dataDir}/notification.txt";
        };
      };

      systemd.services.authelia-main = {
        after = [ "redis-authelia.service" ];
        wants = [ "redis-authelia.service" ];
        serviceConfig = {
          Environment = [
            "AUTHELIA_AUTHENTICATION_BACKEND_LDAP_PASSWORD_FILE=${
              config.sops.secrets."nas-apps/authelia/lldap/admin-password".path
            }"
          ];
          EnvironmentFile = [
            config.sops.secrets."hosts/${config.system.name}/nas/edge-env".path
          ];
        };
      };
    })
  ];
}
