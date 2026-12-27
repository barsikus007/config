#? file manager for the whole storage, accounts come from Authelia
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nas;
  app = cfg.apps.copyparty;
  inherit ((import ../apps/zones.nix).trusted) gateway;
  port = 3923;

  configFile = pkgs.writeText "copyparty.conf" ''
    [global]
      p: ${toString port}
      http-only
      hist: ${app.dataDir}/hist
      # search by name, without hashing the whole storage
      e2dsa
      no-hash: .
      re-maxage: 86400
      # trust the user name only from Traefik
      xff-src: ${gateway}/32
      rproxy: -1
      idp-h-usr: remote-user

    [/]
      ${cfg.storageDir}
      accs:
        rwmd.: @acct
  '';
in
{
  config = lib.mkMerge [
    {
      nas.apps.copyparty = {
        units = [ "copyparty" ];
        #? the whole storage is what the app manages, its own account writes nowhere else
        storage."." = "rw";
        route = {
          subdomain = "files";
          inherit port;
          portal = {
            section = "storage";
            order = 10;
            name = "Files";
            icon = "copyparty";
          };
        };
      };
    }
    (lib.mkIf app.enable {
      systemd.services.copyparty = {
        description = "copyparty file manager";
        wantedBy = [ "multi-user.target" ];
        environment.XDG_CONFIG_HOME = app.dataDir;
        serviceConfig = {
          User = app.user;
          Group = app.group;
          ExecStart = "${lib.getExe pkgs.copyparty} -c ${configFile}";
          Restart = "on-failure";
        };
      };
    })
  ];
}
