#? shared /tank/storage stays as it is on disk: no tmpfiles rule changes an existing path under it,
#? and every unit or container writing it goes through the idmapped view of its app
{
  lib,
  pkgs,
  cfg,
  ...
}:
let
  storage = cfg.nas.storageDir;
  inStorage = p: p == storage || lib.hasPrefix "${storage}/" p;

  fromRules = map (
    rule:
    let
      f = lib.filter (x: x != "") (lib.splitString " " rule);
      at = i: lib.elemAt (f ++ lib.replicate 5 "-") i;
    in
    {
      type = at 0;
      path = at 1;
      mode = at 2;
      user = at 3;
      group = at 4;
    }
  ) cfg.systemd.tmpfiles.rules;
  fromSettings = lib.concatMap (
    byPath:
    lib.concatLists (
      lib.mapAttrsToList (
        path: byType:
        lib.mapAttrsToList (type: v: {
          inherit type path;
          mode = v.mode or "-";
          user = v.user or "-";
          group = v.group or "-";
        }) byType
      ) byPath
    )
  ) (lib.attrValues cfg.systemd.tmpfiles.settings);

  #? "-" or ":..." leave an existing path alone; the root keeps its own fixed rule
  keeps = v: v == "-" || lib.hasPrefix ":" v;
  badRule =
    r:
    lib.elem r.type [
      "d"
      "D"
      "z"
      "Z"
      "f"
      "F"
    ]
    && inStorage r.path
    && r.path != storage
    #? the owner's own setup (link-downloader) manages its paths
    && r.user != cfg.nas.user
    && !(keeps r.mode && keeps r.user && keeps r.group);

  hostPath = p: lib.head (lib.splitString ":" (lib.removePrefix "-" p));
  #? no unit writes the raw storage: neither ReadWritePaths nor a bind from it
  rawWriters = lib.attrNames (
    lib.filterAttrs (
      _: s:
      lib.any inStorage (
        map hostPath (
          lib.toList (s.serviceConfig.ReadWritePaths or [ ]) ++ lib.toList (s.serviceConfig.BindPaths or [ ])
        )
      )
    ) cfg.systemd.services
  );
  #? and every native unit of a writer binds the idmapped view over each path it writes
  native = lib.filter (a: a.container == null && a.nspawn == null) (lib.attrValues writers);
  missingViews = lib.concatMap (
    a:
    let
      paths = lib.attrNames (lib.filterAttrs (_: mode: mode == "rw") a.storage);
      bind = p: "${a.storageSources.${p}}:${lib.removeSuffix "/." "${storage}/${p}"}";
    in
    lib.concatMap (
      u:
      let
        binds = lib.toList (cfg.systemd.services.${u}.serviceConfig.BindPaths or [ ]);
      in
      map (p: "${u} ${p}") (lib.filter (p: !lib.elem (bind p) binds) paths)
    ) a.units
  ) native;
  rawVolume = v: inStorage (hostPath v) && !lib.hasSuffix ":ro" v;
  badVolumes = lib.concatLists (
    lib.mapAttrsToList (
      n: c: map (v: "${n} ${v}") (lib.filter rawVolume c.volumes)
    ) cfg.virtualisation.oci-containers.containers
  );

  #? createHome would chown and chmod the home on every activation
  badHomes = lib.attrNames (lib.filterAttrs (_: u: u.createHome && inStorage u.home) cfg.users.users);

  writers = lib.filterAttrs (_: a: a.enable && lib.elem "rw" (lib.attrValues a.storage)) cfg.nas.apps;

  problems =
    map (r: "tmpfiles ${r.type} ${r.path} ${r.mode} ${r.user} ${r.group}") (
      lib.filter badRule (fromRules ++ fromSettings)
    )
    ++ map (n: "unit ${n} writes the raw storage") rawWriters
    ++ map (v: "unit without the idmapped view: ${v}") missingViews
    ++ map (v: "container volume ${v} writes storage without the idmapped view") badVolumes
    ++ map (n: "account ${n} has createHome inside storage") badHomes
    ++ lib.optional (writers == { }) "no storage writers found";
in
pkgs.runCommand "nas-apps-storage" { } (
  if problems == [ ] then
    "touch $out"
  else
    throw "nas-apps-storage: ${lib.concatStringsSep "; " problems}"
)
