#? universal docker-like systemd hardening for NAS services migrated off compose
#?
#? docker gave four things worth keeping: a mount namespace where only the declared
#? volumes exist, a user namespace, a pid namespace and a capability/seccomp floor
#? `mkContainerLike` reproduces all of them on plain systemd units
#?
#! the network namespace is deliberately NOT reproduced: a docker bridge puts the
#! service on 172.x, which made Syncthing classify LAN peers as WAN (it compares the
#! local/remote subnets). services stay in the host netns and are confined with
#! RestrictAddressFamilies + SocketBindAllow instead. a real netns with a LAN address
#! would need br0 + veth, which means rebuilding host networking
#? the netns now comes from the nas.apps registry (apps/native.nix), which passes it as netnsPath
{ lib }:
let
  inherit (lib)
    mkForce
    mapAttrs
    optionalAttrs
    ;

  #? paths every unit needs even in the strictest profile:
  #? the closure it executes from, NSS/TLS/timezone data, and the runtime dirs
  #? systemd itself talks over. `-` marks a source that may legitimately be absent
  baseReadOnlyPaths = [
    "/nix/store"
    "/etc"
    "-/run/systemd"
    "-/run/dbus"
    "-/run/resolvconf"
  ];
in
{
  /**
    Build a `serviceConfig` fragment that confines a unit roughly as tightly as a
    docker container, and rather tighter in the parts docker leaves open.

    Every value is wrapped in `mkForce`: upstream nixpkgs modules (services.syncthing
    among them) already define some of these keys at normal priority, and two normal
    definitions of the same key are a conflict, not a merge.
  */
  mkContainerLike =
    {
      #? when either is a list, the unit may only bind the ports named here
      bindTcp ? null,
      bindUdp ? null,
      #? analogue of `--device`, entries are "/dev/dri rw" style
      devices ? [ ],
      #? breaks any runtime that JITs
      memoryDenyWriteExecute ? true,
      #? null keeps the unit in the host netns, confined with SocketBindAllow / RestrictAddressFamilies
      netnsPath ? null,
      #? the first thing to turn off when a service hits unexplained EACCES: inside the
      #? namespace every unmapped uid shows up as nobody
      privateUsers ? true,
      #? "strict" hides the whole filesystem and binds back only what is listed,
      #? which is the actual analogue of `docker --volume`. "moderate" keeps the tree
      #? visible and only makes it read-only - a fallback for services that break
      #? under an empty root
      profile ? "strict",
      #? analogue of `--volume src:src:ro`
      readOnlyPaths ? [ ],
      #? analogue of `--volume src:src` (read-write)
      readWritePaths ? [ ],
      #? explicit bind mounts inside unit namespace (e.g. "/src:/dst")
      bindPaths ? [ ],
      umask ? "0027",
    }:
    let
      strict = profile == "strict";

      mountConfinement =
        if strict then
          {
            TemporaryFileSystem = [ "/:ro" ];
            BindReadOnlyPaths = baseReadOnlyPaths ++ readOnlyPaths;
            BindPaths = readWritePaths ++ bindPaths;
          }
        else
          {
            ProtectSystem = "strict";
            ProtectHome = true;
            ReadWritePaths = readWritePaths;
            ReadOnlyPaths = readOnlyPaths;
          }
          // optionalAttrs (bindPaths != [ ]) {
            BindPaths = bindPaths;
          };

      socketConfinement = optionalAttrs (bindTcp != null || bindUdp != null) {
        SocketBindDeny = "any";
        SocketBindAllow =
          map (port: "tcp:${toString port}") (if bindTcp == null then [ ] else bindTcp)
          ++ map (port: "udp:${toString port}") (if bindUdp == null then [ ] else bindUdp);
      };
    in
    mapAttrs (_: mkForce) (
      mountConfinement
      // socketConfinement
      // optionalAttrs (netnsPath != null) { NetworkNamespacePath = netnsPath; }
      // {
        #? namespaces
        PrivateTmp = true;
        PrivateMounts = true;
        PrivateUsers = privateUsers;
        PrivatePIDs = true;
        PrivateIPC = true;
        RemoveIPC = true;
        KeyringMode = "private";
        ProtectProc = "invisible";
        #? "pid" also hides /proc/meminfo and friends, which some runtimes read
        ProcSubset = "pid";

        #? privileges
        NoNewPrivileges = true;
        #? an empty assignment clears the set, unlike the deny-list upstream syncthing uses
        CapabilityBoundingSet = [ "" ];
        AmbientCapabilities = [ "" ];
        RestrictSUIDSGID = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = memoryDenyWriteExecute;
        RestrictRealtime = true;

        #? kernel surface
        ProtectClock = true;
        ProtectControlGroups = false;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        RestrictNamespaces = true;
        SystemCallArchitectures = "native";
        #! @resources is NOT rejected: it covers setrlimit, which Syncthing calls
        #! at startup to raise RLIMIT_NOFILE, and docker's own seccomp profile allows it
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
        ];
        SystemCallErrorNumber = "EPERM";

        #? devices
        #? disabled when physical devices (e.g. GPU) are passed
        PrivateDevices = devices == [ ];
        DevicePolicy = "closed";
        #? /dev/dri is a directory, systemd DeviceAllow requires char-drm class or device node
        DeviceAllow = map (
          dev:
          let
            parts = lib.splitString " " dev;
            node = builtins.head parts;
            rest = builtins.tail parts;
            mapped = if node == "/dev/dri" then "char-drm" else node;
          in
          lib.concatStringsSep " " ([ mapped ] ++ rest)
        ) devices;

        #? network, host namespace on purpose (see the note at the top of this file)
        #! AF_NETLINK is not optional for anything Go: net.Interfaces() needs it, and
        #! without it Syncthing loses local discovery and LAN/WAN classification, which
        #! is the whole reason this service left the docker bridge
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
        ];

        UMask = umask;
      }
    );
}
