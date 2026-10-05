#? host paths of the storage entries of a nas.apps.<n> block
{ lib, nas }:
rec {
  storagePath = p: lib.removeSuffix "/." "${nas.storageDir}/${p}";
  storageOf = mode: a: map storagePath (lib.attrNames (lib.filterAttrs (_: m: m == mode) a.storage));
  #? only ro paths keep the host GID. rw mounts map it to the app GID
  storageGroups = a: lib.optional (lib.elem "ro" (lib.attrValues a.storage)) nas.group;
  #? where the idmapped view of a read-write path is mounted on the host
  mountDir = name: p: "/run/nas-storage/${name}${lib.removePrefix nas.storageDir (storagePath p)}";
}
