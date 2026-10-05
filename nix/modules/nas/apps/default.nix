#? unified registry of NAS apps: one `nas.apps.<n>` block per service, whatever its runtime
#? the runtime modules (native, podman, nspawn) and the port/zone firewalls hang off the same block
{
  lib,
  config,
  options,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.nas;
  zones = import ./zones.nix;
  enabled = lib.filterAttrs (_: a: a.enable) cfg.apps;
  storagePaths = lib.unique (
    lib.concatMap (a: map storagePath (lib.attrNames a.storage)) (lib.attrValues enabled)
  );
  hostName = config.system.name;
  #? Linux interface names (IFNAMSIZ) cap the veth name: lib/netns.nix keeps 12 chars of the app name
  vethKey = builtins.substring 0 12;
  bridged = lib.filterAttrs (_: a: a.zone != "host") enabled;
  top = config;
  inherit
    (import ../lib/storage.nix {
      inherit lib;
      nas = cfg;
    })
    storagePath
    mountDir
    ;
  #? the formula only seeds users.users/groups; options.uid reads the account back, so it never recurses
  defaultId = a: 20000 + zones.${a.zone}.uidBase + a.ip;

  portType = types.either types.port (
    types.submodule {
      options = {
        host = mkOption {
          type = types.port;
          description = "Port on the host";
        };
        app = mkOption {
          type = types.port;
          description = "Port of the app";
        };
      };
    }
  );

  appModule =
    { name, config, ... }:
    {
      options = {
        enable = lib.mkEnableOption "the NAS app";

        zone = mkOption {
          type = types.enum (builtins.attrNames zones);
          default = "trusted";
          description = "Network zone: trusted (br-srv), untrusted (br-untrusted) or host (the host network)";
        };

        ip = mkOption {
          type = types.ints.between 1 254;
          default =
            2 + lib.mod (lib.fromHexString (builtins.substring 0 8 (builtins.hashString "sha256" name))) 252;
          defaultText = "2 + (first 32 bits of SHA-256(name) mod 252)";
          description = "Last octet in the zone. Set it only to resolve a name hash collision";
        };

        address = mkOption {
          type = types.str;
          readOnly = true;
          default = "${zones.${config.zone}.prefix}${toString config.ip}";
          description = "Address of the app, the name of the app resolves to it in /etc/hosts";
        };

        units = mkOption {
          type = types.listOf types.str;
          default = [ name ];
          description = "Native only: systemd units placed into the app netns and hardened";
        };

        user = mkOption {
          type = types.str;
          default = name;
          description = "Account the app runs as";
        };

        group = mkOption {
          type = types.str;
          default = config.user;
          description = "Group of the app account";
        };

        uid = mkOption {
          type = types.int;
          readOnly = true;
          default = if config.enable then top.users.users.${config.user}.uid else defaultId config;
          description = "Real uid of the app account: 20000 + zone base + ip unless a module sets its own";
        };

        gid = mkOption {
          type = types.int;
          readOnly = true;
          default = if config.enable then top.users.groups.${config.group}.gid else defaultId config;
          description = "Real gid of the app group: 20000 + zone base + ip unless a module sets its own";
        };

        groups = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Host groups of the app account: native units get them as SupplementaryGroups, podman maps them identically";
        };

        dataDir = mkOption {
          type = types.nullOr types.str;
          default = "${cfg.appdataDir}/${name}";
          #? check before service modules use the path in volume strings
          apply =
            dir:
            assert lib.assertMsg (
              dir != null || !config.enable || (config.container == null && config.nspawn == null)
            ) "nas.apps.${name}: Podman and nspawn need a non-null dataDir";
            dir;
          description = "State directory for the app account. Set to null for native apps that need no directory";
        };

        storage = mkOption {
          type = types.attrsOf (
            types.enum [
              "ro"
              "rw"
            ]
          );
          default = { };
          description = "Paths under nas.storageDir the app sees, read-only or read-write";
        };

        storageSources = mkOption {
          type = types.attrsOf types.str;
          readOnly = true;
          default = lib.mapAttrs (
            p: mode: if mode == "rw" then mountDir name p else storagePath p
          ) config.storage;
          description = "Host path to bind for each storage entry: read-write ones come through the idmapped mount";
        };

        secrets = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Sops keys under hosts/<host>/nas/, each app gets its own copy owned by its account";
        };

        hardening = {
          profile = mkOption {
            type = types.enum [
              "strict"
              "moderate"
              "off"
            ];
            default = "moderate";
            description = "Sandbox profile of native units, \"off\" only with a reason next to the app";
          };
          gpu = mkOption {
            type = types.bool;
            default = false;
            description = "Pass nas.gpuDevices and the video/render groups";
          };
          jit = mkOption {
            type = types.bool;
            default = false;
            description = "The runtime JITs (Node, .NET, JVM): allow writable-executable memory";
          };
          extra = mkOption {
            type = types.attrs;
            default = { };
            description = "Extra arguments of mkContainerLike";
          };
        };

        route = mkOption {
          type = types.nullOr (types.submodule (import ./../lib/route-options.nix { inherit lib; } name));
          default = null;
          description = "Traefik route to the app, published as nas.edge.routes.<name>";
        };

        ports = {
          tcp = mkOption {
            type = types.listOf portType;
            default = [ ];
            description = "Inbound TCP ports delivered to the app address: a port, or { host; app; } to publish it under another number";
          };
          udp = mkOption {
            type = types.listOf portType;
            default = [ ];
            description = "Inbound UDP ports delivered to the app address, same forms as tcp";
          };
        };

        allow = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Outbound TCP to bridged apps as app:port, using the destination port after DNAT";
        };

        allowUsers = mkOption {
          type = types.attrsOf (types.listOf types.port);
          default = { };
          description = "TCP ports each host account with a fixed UID may reach on this app";
        };

        container = mkOption {
          type = types.nullOr (types.attrsOf types.anything);
          default = null;
          description = "Podman runtime: attributes of virtualisation.oci-containers.containers.<name> without ports/networks; directories are created only for volume sources under dataDir that end with a slash";
        };

        patches = mkOption {
          type = types.listOf types.path;
          default = [ ];
          description = "Podman: apply unified diffs in order from the image working directory, stripping one path component";
        };

        postPatch = mkOption {
          type = types.lines;
          default = "";
          description = "Podman: run shell commands inside the container after patches and before container.cmd";
        };

        autoUpdate = mkOption {
          type = types.bool;
          default =
            (config.container.imageFile or null) == null
            && (config.container.imageStream or null) == null
            && lib.any (tag: lib.hasSuffix tag (config.container.image or "")) [
              ":latest"
              ":stable"
            ];
          defaultText = "true for registry images tagged latest or stable";
          description = "Let Podman update the image from its registry and restart the app when the digest changes";
        };

        containerUid = mkOption {
          type = types.int;
          default = 0;
          description = "Podman: uid inside the container that maps to the app account";
        };

        containerGid = mkOption {
          type = types.int;
          default = config.containerUid;
          description = "Podman: gid inside the container that maps to the app group";
        };

        nspawn = mkOption {
          #? raw: `anything` would wrap a `config` module function and hide its arguments
          type = types.nullOr (types.attrsOf types.raw);
          default = null;
          description = "Nspawn runtime: attributes of containers.<name>";
        };
      };
    };
in
{
  imports = [
    ./native.nix
    ./podman.nix
    ./ports.nix
    ./nspawn.nix
    ./untrusted.nix
    ./stack.nix
  ];

  options.nas.apps = mkOption {
    type = types.attrsOf (types.submodule appModule);
    default = { };
    description = "NAS apps, one block per service";
  };

  config = lib.mkMerge [
    {
      assertions =
        lib.mapAttrsToList
          (key: names: {
            assertion = builtins.length names == 1;
            message = "nas.apps: ${lib.concatStringsSep ", " names} share the same zone/ip ${key}";
          })
          (lib.groupBy (n: "${enabled.${n}.zone}/${toString enabled.${n}.ip}") (builtins.attrNames enabled))
        ++ lib.mapAttrsToList (user: names: {
          assertion = builtins.length names == 1;
          message = "nas.apps: ${lib.concatStringsSep ", " names} run as the same user ${user}";
        }) (lib.groupBy (n: enabled.${n}.user) (builtins.attrNames enabled))
        ++ lib.mapAttrsToList (key: names: {
          assertion = builtins.length names == 1;
          message = "nas.apps: ${lib.concatStringsSep ", " names} give the same veth name vb-${key}, the first 12 characters of the name must differ";
        }) (lib.groupBy vethKey (builtins.attrNames bridged))
        ++ lib.mapAttrsToList (name: a: {
          assertion = a.zone == "host" || a.ip != 1;
          message = "nas.apps.${name}: ip 1 of the ${a.zone} zone is its gateway";
        }) enabled
        ++ lib.mapAttrsToList (name: a: {
          assertion = a.container == null || a.nspawn == null;
          message = "nas.apps.${name}: container and nspawn are mutually exclusive";
        }) enabled;

      #? network.target is already active when a switch adds the bridge
      #? without the table the zone is open: nspawn containers and the netns of the other apps (podman and native units are bound to it) do not start without nftables
      systemd.services = lib.mapAttrs' (
        name: a:
        let
          units = [
            "nftables.service"
          ]
          ++ lib.optional (
            !config.networking.useNetworkd
          ) "network-addresses-${zones.${a.zone}.bridge}.service";
        in
        lib.nameValuePair (if a.nspawn != null then "container@${name}" else "netns-${name}") {
          requires = units;
          after = units;
        }
      ) bridged;

      networking.hosts = lib.mkMerge (lib.mapAttrsToList (name: a: { ${a.address} = [ name ]; }) enabled);

      users.users = lib.mapAttrs' (
        _: a:
        lib.nameValuePair a.user {
          isSystemUser = true;
          uid = lib.mkDefault (defaultId a);
          inherit (a) group;
          extraGroups = a.groups;
        }
      ) enabled;
      users.groups = lib.mapAttrs' (
        _: a: lib.nameValuePair a.group { gid = lib.mkDefault (defaultId a); }
      ) enabled;

      systemd.tmpfiles.rules =
        lib.mapAttrsToList (_: a: "d ${a.dataDir} 0750 ${a.user} ${a.group} -") (
          lib.filterAttrs (_: a: a.dataDir != null) enabled
        )
        #? nobody else creates the storage paths of the apps, BindPaths fail on a clean host;
        #? ":" keeps the mode and owner of an existing path, the storage on disk is never touched
        ++ map (p: "d ${p} :0755 :${cfg.user} :${cfg.group} -") (lib.remove cfg.storageDir storagePaths);

      nas.edge.routes = lib.mapAttrs (_: a: a.route) (lib.filterAttrs (_: a: a.route != null) enabled);
    }

    (lib.optionalAttrs (options ? sops) {
      sops.secrets = lib.concatMapAttrs (
        name: a:
        lib.listToAttrs (
          map (
            s:
            lib.nameValuePair "nas-apps/${name}/${s}" {
              key = "hosts/${hostName}/nas/${s}";
              owner = a.user;
              mode = "0400";
            }
          ) a.secrets
        )
      ) enabled;
    })
  ];
}
