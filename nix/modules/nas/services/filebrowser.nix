{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.nas;
  app = cfg.apps.filebrowser;
  fbCfg = cfg.filebrowser;
in
{
  config = lib.mkMerge [
    {
      nas.apps.filebrowser = {
        #? the whole storage is what the app manages, its own account writes nowhere else
        storage."." = "rw";
        route = {
          subdomain = "files";
          portal = {
            section = "storage";
            order = 10;
            name = "Files";
          };
          port = config.services.filebrowser.settings.port;
        };
      };
    }
    (lib.mkIf app.enable {
      services.filebrowser = {
        enable = true;
        inherit (app) user group;

        settings = {
          inherit (fbCfg) root;
          address = "0.0.0.0";
          database = "${app.dataDir}/database.db";
        };
      };

      #? expose filebrowser CLI globally on the host
      environment.systemPackages = [ config.services.filebrowser.package ];

      #? prevent upstream nixpkgs module from resetting mode 0700 on root and on the data dir of the registry
      systemd.tmpfiles.settings.filebrowser = {
        "${config.services.filebrowser.settings.root}" = lib.mkForce { };
        "${app.dataDir}" = lib.mkForce { };
      };

      systemd.services.filebrowser = {
        #? declarative database, root scope, and auth configuration before service starts
        preStart =
          let
            fb = lib.getExe config.services.filebrowser.package;
            db = config.services.filebrowser.settings.database;
          in
          ''
            if [ ! -f "${db}" ]; then
              ${fb} config init -d "${db}" --root "${fbCfg.root}"
            fi
            ${fb} config set -d "${db}" --root "${fbCfg.root}"

            ${fb} config set -d "${db}" --auth.method=proxy --auth.header="Remote-User"
            if ! ${fb} users ls -d "${db}" 2>/dev/null | ${pkgs.gnugrep}/bin/grep -qw "admin"; then
              ${fb} users add admin "unused-authelia-proxy-pw" --perm.admin -d "${db}" --scope "." || true
            else
              ${fb} users update admin -d "${db}" --scope "." || true
            fi
          '';
      };
    })
  ];
}
