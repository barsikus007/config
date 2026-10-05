#? nspawn runtime of the registry: containers.<n> on the bridge of the app zone
{ lib, config, ... }:
let
  cfg = config.nas;
  zones = import ./zones.nix;
  enabled = lib.filterAttrs (_: a: a.enable) cfg.apps;
  nspawn = lib.filterAttrs (_: a: a.nspawn != null) enabled;
  hosts = lib.mapAttrs' (name: a: lib.nameValuePair a.address [ name ]) enabled;
in
{
  config = {
    assertions = lib.concatLists (
      lib.mapAttrsToList (name: a: [
        {
          assertion = a.zone != "host";
          message = "nas.apps.${name}: nspawn needs a bridge zone, not host";
        }
        {
          assertion = a.hardening.profile != "strict";
          message = "nas.apps.${name}: hardening.profile does not apply to nspawn, the container is the sandbox";
        }
      ]) nspawn
    );

    containers = lib.mapAttrs (
      name: a:
      let
        zone = zones.${a.zone};
      in
      lib.mkMerge [
        a.nspawn
        {
          autoStart = lib.mkDefault true;
          privateNetwork = lib.mkDefault true;
          hostBridge = lib.mkDefault zone.bridge;
          localAddress = lib.mkDefault "${a.address}/${toString zone.prefixLength}";

          bindMounts."/var/lib/${name}" = {
            hostPath = lib.mkDefault a.dataDir;
            isReadOnly = lib.mkDefault false;
          };

          config.system.stateVersion = lib.mkDefault config.system.stateVersion;
          config.users.users.${a.user} =
            { config, ... }:
            {
              inherit (a) uid group;
              isSystemUser = lib.mkDefault (!config.isNormalUser);
            };
          config.users.groups.${a.group}.gid = a.gid;

          config.networking = {
            defaultGateway = zone.gateway;
            nameservers = [ cfg.edge.routerIp ];
            inherit hosts;
            #? ports.nix opens only the guest ports named by routes, publications and clients
          };
        }
        (lib.mkIf a.hardening.gpu {
          config.hardware.graphics.enable = true;
          config.users.users.${a.user}.extraGroups = [
            "video"
            "render"
          ];
          #? /dev/dri is a directory, systemd DeviceAllow requires char-drm class or device node
          allowedDevices = map (node: {
            node = if node == "/dev/dri" then "char-drm" else node;
            modifier = "rw";
          }) cfg.gpuDevices;
          bindMounts = lib.genAttrs cfg.gpuDevices (dev: {
            hostPath = dev;
            isReadOnly = false;
          });
        })
      ]
    ) nspawn;
  };
}
