#? native Forgejo, accounts come from Authelia: the first one to sign in becomes the admin
{ config, lib, ... }:
let
  app = config.nas.apps.forgejo;
  inherit (config.networking) fqdn hostName;
  inherit ((import ../apps/zones.nix).trusted) gateway;
  sshPort = 2222;
in
{
  config = lib.mkMerge [
    {
      nas.apps = {
        postgres.enable = lib.mkIf app.enable true;

        forgejo = {
          #? pcre2
          hardening.jit = true;
          ports.tcp = [
            {
              host = 22222;
              app = sshPort;
            }
          ];
          route = {
            subdomain = "git";
            port = config.services.forgejo.settings.server.HTTP_PORT;
            portal = {
              section = "dev";
              order = 5;
            };
          };
        };
      };
    }

    (lib.mkIf app.enable {
      services.forgejo = {
        enable = true;
        inherit (app) user group;
        stateDir = app.dataDir;
        database.type = "postgres";
        lfs.enable = true;

        settings = {
          server = {
            DOMAIN = "git.${fqdn}";
            ROOT_URL = "https://git.${fqdn}/";
            HTTP_ADDR = "0.0.0.0";
            START_SSH_SERVER = true;
            #? Authelia blocks git over HTTPS, so clone over SSH from the LAN
            SSH_DOMAIN = "${lib.toLower hostName}.lan";
            SSH_PORT = (lib.head app.ports.tcp).host;
            SSH_LISTEN_PORT = sshPort;
          };
          service = {
            DISABLE_REGISTRATION = true;
            REQUIRE_SIGNIN_VIEW = true;
            #! whoever reaches the port directly can be anyone, nas-access lets in only Traefik and the probe
            ENABLE_REVERSE_PROXY_AUTHENTICATION = true;
            ENABLE_REVERSE_PROXY_AUTO_REGISTRATION = true;
            ENABLE_REVERSE_PROXY_EMAIL = true;
          };
          security = {
            #? Traefik runs on the host, by default Forgejo trusts the headers only from loopback
            REVERSE_PROXY_TRUSTED_PROXIES = gateway;
            REVERSE_PROXY_AUTHENTICATION_USER = "Remote-User";
            REVERSE_PROXY_AUTHENTICATION_EMAIL = "Remote-Email";
          };
          session.COOKIE_SECURE = true;
          #? code search over all repositories
          indexer.REPO_INDEXER_ENABLED = true;
        };
      };
    })
  ];
}
