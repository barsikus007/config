#? native LLDAP lightweight authentication server
{ lib, config, ... }:
let
  cfg = config.nas;
  app = cfg.apps.lldap;
  envFile = config.sops.secrets."hosts/${config.system.name}/nas/edge-env".path;
  secretPath = config.sops.secrets."nas-apps/lldap/lldap/admin-password".path;
in
{
  config = lib.mkMerge [
    {
      nas.apps.lldap = {
        #? the admin password is shared with authelia, each app gets its own copy
        secrets = [ "lldap/admin-password" ];
        route.port = config.services.lldap.settings.http_port;
        route.portal = {
          section = "monitoring";
          order = 70;
          name = "LLDAP";
        };
      };
    }
    (lib.mkIf app.enable {
      services.lldap = {
        enable = true;
        environmentFile = envFile;
        silenceForceUserPassResetWarning = true;

        settings = {
          #? listen on all interfaces for LDAP queries (host services + docker containers like gitlab)
          ldap_host = "0.0.0.0";

          #? WebUI bound to lldap's dedicated loopback IP
          http_host = app.address;
          http_url = "https://lldap.${config.networking.fqdn}";

          ldap_base_dn = cfg.ldap.baseDn;
          ldap_user_dn = cfg.ldap.adminUser;
          ldap_user_email = cfg.ldap.adminEmail;
          ldap_user_pass_file = secretPath;

          #? preserve existing private key from docker to keep existing passwords valid
          key_file = "${app.dataDir}/private_key";

          database_url = "sqlite://${app.dataDir}/users.db?mode=rwc";
        };
      };
    })
  ];
}
