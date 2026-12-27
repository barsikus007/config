#? native runtime of the registry: the netns of the app and hardened, netns-bound systemd units
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nas;
  zones = import ./zones.nix;
  mkNetns = import ../lib/netns.nix { inherit pkgs; };
  inherit (import ../lib/hardening.nix { inherit lib; }) mkContainerLike;

  enabled = lib.filterAttrs (_: a: a.enable) cfg.apps;
  #? nspawn builds its own network, so only native and podman apps get a netns here
  hasNetns = a: a.zone != "host" && a.nspawn == null;
  native = lib.filterAttrs (_: a: a.container == null && a.nspawn == null) enabled;

  inherit
    (import ../lib/storage.nix {
      inherit lib;
      nas = cfg;
    })
    storageOf
    storageGroups
    storagePath
    mountDir
    ;

  #? precreate StateDirectory with the fixed app owner so systemd skips the idmapped mount
  privateStateRules =
    a: u:
    let
      service = config.systemd.services.${u};
      sc = service.serviceConfig;
      dynamic = lib.elem (lib.toLower (toString (sc.DynamicUser or false))) [
        "1"
        "yes"
        "true"
        "on"
      ];
      mode = toString (sc.StateDirectoryMode or "0755");
      paths = lib.concatMap (lib.splitString " ") (lib.toList (sc.StateDirectory or [ ]));
    in
    lib.optionals (service.enable && dynamic && sc.User == a.user && sc.Group == a.group) (
      map (p: "d /var/lib/private/${p} :${mode} :${a.user} :${a.group} -") paths
    );

  rwPaths = a: lib.attrNames (lib.filterAttrs (_: m: m == "rw") a.storage);
  #? the units that see the storage of the app
  storageUnits =
    name: a:
    if a.container != null then
      [ "podman-${name}.service" ]
    else if a.nspawn != null then
      [ "container@${name}.service" ]
    else
      map (u: "${u}.service") a.units;

  storageUid = config.users.users.${cfg.user}.uid;
  storageGid = config.users.groups.${cfg.group}.gid;

  #? the owner of the storage on disk is seen as the app account and stays the owner of what the app writes:
  #? the storage keeps its owner, group and modes whoever writes it
  idmapUnit =
    name: a:
    let
      idmap = "u:${toString storageUid}:${toString a.uid}:1 g:${toString storageGid}:${toString a.gid}:1";
    in
    {
      description = "Idmapped storage of the NAS app ${name}";
      requiredBy = storageUnits name a;
      before = storageUnits name a;
      unitConfig.RequiresMountsFor = [ cfg.storageDir ];
      path = [ pkgs.util-linux ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = lib.concatMapStrings (p: ''
        mountpoint --quiet ${mountDir name p} || mount --mkdir --bind --options X-mount.idmap='${idmap}' ${storagePath p} ${mountDir name p}
      '') (rwPaths a);
      #? lazy: the sandboxes of running units keep their own copy of the mount
      preStop = lib.concatMapStrings (p: ''
        umount --lazy ${mountDir name p}
      '') (rwPaths a);
    };

  unit =
    name: a:
    let
      h = a.hardening;
      rw = storageOf "rw" a;
      #? the read-write storage comes only through the idmapped view, never as the raw path
      idBinds = map (p: "${mountDir name p}:${storagePath p}") (rwPaths a);
      groups =
        a.groups
        ++ storageGroups a
        ++ lib.optionals h.gpu [
          "video"
          "render"
        ];
      netnsPath = "/run/netns/${name}";
    in
    {
      bindsTo = lib.optional (a.zone != "host") "netns-${name}.service";
      after = lib.optional (a.zone != "host") "netns-${name}.service";
      serviceConfig = {
        User = lib.mkDefault a.user;
        Group = lib.mkDefault a.group;
        SupplementaryGroups = groups;
      }
      // (
        if h.profile == "off" then
          {
            UMask = lib.mkDefault (if rw != [ ] then "0022" else "0027");
          }
          // lib.optionalAttrs (idBinds != [ ]) { BindPaths = idBinds; }
          // lib.optionalAttrs (a.zone != "host") { NetworkNamespacePath = netnsPath; }
        else
          mkContainerLike (
            {
              inherit (h) profile;
              readWritePaths = lib.optional (a.dataDir != null) a.dataDir;
              readOnlyPaths = storageOf "ro" a;
              devices = lib.optionals h.gpu (map (d: "${d} rw") cfg.gpuDevices);
              memoryDenyWriteExecute = !h.jit;
              #? supplementary groups are lost in a user namespace
              privateUsers = h.profile == "strict" && groups == [ ];
              netnsPath = if a.zone == "host" then null else netnsPath;
            }
            #? files written to the storage stay readable for the other apps, as when everything ran as admin
            // lib.optionalAttrs (rw != [ ]) { umask = "0022"; }
            // h.extra
            // {
              bindPaths = idBinds ++ (h.extra.bindPaths or [ ]);
            }
          )
      );
    };
in
{
  config = {
    systemd.tmpfiles.rules = lib.unique (
      lib.concatMap (a: lib.concatMap (privateStateRules a) a.units) (lib.attrValues native)
    );

    systemd.services = lib.mkMerge (
      lib.mapAttrsToList (
        name: a:
        lib.optionalAttrs (hasNetns a) {
          "netns-${name}" = mkNetns {
            inherit name;
            ip = a.address;
            inherit (zones.${a.zone}) gateway prefixLength;
            bridge = zones.${a.zone}.bridge;
            unprivilegedPorts = true;
          };
        }
      ) enabled
      ++ lib.mapAttrsToList (name: a: lib.genAttrs a.units (_: unit name a)) native
      ++ lib.mapAttrsToList (name: a: {
        "nas-storage-${name}" = idmapUnit name a;
      }) (lib.filterAttrs (_: a: rwPaths a != [ ]) enabled)
    );
  };
}
