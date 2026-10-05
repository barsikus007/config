#? podman uid/gid maps of nas.apps: no overlap on either side, special ids go where they should
#? (the kernel rejects a map that overlaps on the container or the host side)
{
  lib,
  check,
  eval,
  ...
}:
let
  cfg =
    (eval {
      users.groups.g.gid = 700;
      users.groups.storage.gid = 701;
      nas.group = "storage";
      nas.apps = {
        plain = {
          enable = true;
          container.image = "img";
        };
        #? the chromium image: user 1000, group 100, GPU
        gpu = {
          enable = true;
          zone = "untrusted";
          containerUid = 1000;
          containerGid = 100;
          hardening.gpu = true;
          container.image = "img";
        };
        #? rw maps the storage GID to the app GID, only g needs an extra mapping
        shared = {
          enable = true;
          containerUid = 911;
          storage.d = "rw";
          groups = [ "g" ];
          container.image = "img";
        };
        reader = {
          enable = true;
          storage.m = "ro";
          container.image = "img";
        };
        mixed = {
          enable = true;
          storage.d = "rw";
          storage.m = "ro";
          container.image = "img";
        };
      };
    }).config;
  inherit (cfg.virtualisation.oci-containers) containers;
  #? [{ c; h; n; }] of the --<flag>=c:h:n arguments of the container
  ranges =
    flag:
    lib.mapAttrs (
      _: container:
      lib.concatMap (
        arg:
        let
          m = builtins.match "--${flag}=([0-9]+):([0-9]+):([0-9]+)" arg;
          num = i: lib.toInt (lib.elemAt m i);
        in
        lib.optional (m != null) {
          c = num 0;
          h = num 1;
          n = num 2;
        }
      ) container.extraOptions
    ) containers;
  uids = ranges "uidmap";
  gids = ranges "gidmap";
  sorted = key: lib.sort (a: b: a.${key} < b.${key});
  #? ranges next to each other with no gap, the first at 0 and the last ending at 65536
  covers =
    m:
    lib.foldl' (end: r: if r.c != end || r.n == 0 then null else r.c + r.n) 0 (sorted "c" m) == 65536;
  disjoint =
    m:
    lib.foldl' (end: r: if end == null || r.h < end then null else r.h + r.n) 0 (sorted "h" m) != null;
  valid =
    maps:
    lib.all (m: covers m && disjoint m) (lib.attrValues maps)
    && disjoint (lib.filter (r: r.h >= 1000000) (lib.concatLists (lib.attrValues maps)));
  has =
    m: c: h:
    lib.elem {
      inherit c h;
      n = 1;
    } m;
  keeps =
    name: group:
    let
      gid = cfg.users.groups.${group}.gid;
    in
    has gids.${name} gid gid && lib.elem "--group-add=${toString gid}" containers.${name}.extraOptions;
in
check {
  "uid maps cover the container and do not overlap" = valid uids;
  "gid maps cover the container and do not overlap" = valid gids;
  "plain: root is the app account" =
    has uids.plain 0 cfg.nas.apps.plain.uid && has gids.plain 0 cfg.nas.apps.plain.gid;
  "plain: no extra groups" = !lib.any (lib.hasPrefix "--group-add") containers.plain.extraOptions;
  "gpu: non-root user and group map to the app account" =
    has uids.gpu 1000 cfg.nas.apps.gpu.uid && has gids.gpu 100 cfg.nas.apps.gpu.gid;
  "gpu: devices and groups" =
    containers.gpu.devices == cfg.nas.gpuDevices && keeps "gpu" "video" && keeps "gpu" "render";
  "rw keeps only the explicit group" =
    keeps "shared" "g"
    && !has gids.shared 100 100
    && !has gids.shared 701 701
    &&
      lib.filter (lib.hasPrefix "--group-add=") containers.shared.extraOptions == [ "--group-add=700" ];
  "ro and mixed storage keep the configured group" =
    keeps "reader" "storage" && keeps "mixed" "storage";
  "shared: rw storage uses the idmapped view" =
    lib.elem "/run/nas-storage/shared/d:/tank/storage/d:rw" containers.shared.volumes;
}
