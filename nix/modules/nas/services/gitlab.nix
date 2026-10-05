#? GitLab omnibus in podman: the nixpkgs module is newer than the running data (backup/restore only on the same version)
{ lib, config, ... }:
let
  cfg = config.nas;
  app = cfg.apps.gitlab;
  ldapPassword = config.sops.secrets."nas-apps/gitlab/lldap/admin-password".path;
  userDn = "ou=people,${cfg.ldap.baseDn}";
in
{
  config = lib.mkMerge [
    {
      nas.apps.gitlab = {
        allow = [ "lldap:3890" ];
        #? default 175 collides with influxdb
        ip = 25;
        #? 22 is the ssh of the host
        ports.tcp = [
          {
            host = 22222;
            app = 22;
          }
        ];
        secrets = [ "lldap/admin-password" ];
        route.port = 80;
        route.portal = {
          section = "dev";
          order = 10;
          name = "GitLab";
        };
        container = {
          image = "docker.io/gitlab/gitlab-ce:latest";
          extraOptions = [
            "--shm-size=256m"
            #? omnibus needs about 30s to stop its services before Podman sends SIGKILL
            "--stop-timeout=90"
          ];
          environment.GITLAB_OMNIBUS_CONFIG = /* ruby */ ''
            external_url 'https://gitlab.${config.networking.fqdn}'
            nginx['listen_https'] = false
            nginx['listen_port'] = 80
            #? sysctl of the host cannot be set from the container
            package['modify_kernel_parameters'] = false
            gitlab_rails['ldap_enabled'] = true
            gitlab_rails['ldap_servers'] = { 'main' => {
              'label' => 'NAS',
              'host' => 'lldap',
              'port' => 3890,
              'encryption' => 'plain',
              'uid' => 'uid',
              'base' => '${userDn}',
              'bind_dn' => 'uid=${cfg.ldap.adminUser},${userDn}',
              'password' => File.read('/run/secrets/ldap-password').strip,
              'active_directory' => false,
              'user_filter' => '(&(objectclass=person)(memberof=cn=git_user,ou=groups,${cfg.ldap.baseDn}))',
              'attributes' => {
                'username' => 'uid',
                'email' => 'mail',
                'name' => 'displayName',
                'first_name' => 'givenName',
                'last_name' => 'sn',
              },
            } }
          '';
          volumes = [
            "${app.dataDir}/config/:/etc/gitlab/"
            "${app.dataDir}/logs/:/var/log/gitlab/"
            "${app.dataDir}/data/:/var/opt/gitlab/"
            "${ldapPassword}:/run/secrets/ldap-password:ro"
            "/etc/localtime:/etc/localtime:ro"
          ];
        };
      };
    }
    (lib.mkIf app.enable {
      #? the password is read by omnibus at start
      sops.secrets."nas-apps/gitlab/lldap/admin-password".restartUnits = [ "podman-gitlab.service" ];
    })
  ];
}
