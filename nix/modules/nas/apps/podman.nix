#? podman runtime of the registry: the container joins the netns of the app, its root is the app account
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nas;
  zones = import ./zones.nix;
  pm = import ../lib/podman-map.nix { inherit lib; };
  inherit
    (import ../lib/storage.nix {
      inherit lib;
      nas = cfg;
    })
    storageGroups
    storagePath
    ;

  enabled = lib.filterAttrs (_: a: a.enable) cfg.apps;
  podman = lib.filterAttrs (_: a: a.container != null) enabled;
  autoUpdate = lib.any (a: a.autoUpdate) (lib.attrValues podman);

  gid = g: config.users.groups.${g}.gid;

  #? podman, unlike docker, does not create the source of a bind volume: a source under dataDir written with a trailing slash is a directory of the app
  volumeDirs =
    a:
    lib.unique (
      lib.filter (d: d != a.dataDir) (
        map (lib.removeSuffix "/") (
          lib.filter (s: lib.hasPrefix "${a.dataDir}/" s && lib.hasSuffix "/" s) (
            map (v: builtins.head (lib.splitString ":" v)) (a.container.volumes or [ ])
          )
        )
      )
    );

  #? groups of the host the container process keeps: mapped identically and added to the process
  hostGids =
    a:
    lib.unique (
      map gid (a.groups ++ storageGroups a)
      ++ lib.optionals a.hardening.gpu [
        (gid "video")
        (gid "render")
      ]
    );

  needsPatch = a: a.patches != [ ] || a.postPatch != "";
  patchDir = "/run/nas-patch";
  patchAssertions = lib.mapAttrsToList (name: a: {
    assertion =
      a.container != null && (a.container.cmd or [ ]) != [ ] && (a.container.entrypoint or null) == null;
    message = "nas.apps.${name}: patches and postPatch require the full command in container.cmd and no container.entrypoint";
  }) (lib.filterAttrs (_: needsPatch) enabled);

  mkContainer =
    name: a:
    let
      c = a.container;
      patches = lib.imap0 (i: file: {
        inherit file;
        target = "${patchDir}/${toString i}-${baseNameOf file}";
      }) a.patches;
      start = pkgs.writeText "${name}-start.sh" ''
        set -e
        ${lib.concatMapStringsSep "\n" (p: ''
          ${patchDir}/patch --strip=1 --force --fuzz=0 --no-backup-if-mismatch --reject-file=- --input=${lib.escapeShellArg p.target}
        '') patches}
        ${a.postPatch}
        exec "$@"
      '';
      base = pm.subBase zones.${a.zone}.uidBase a.ip;
      gids = hostGids a;
      uidmap = pm.mkMap base [
        {
          c = a.containerUid;
          h = a.uid;
        }
      ];
      gidmap = pm.mkMap base (
        [
          {
            c = a.containerGid;
            h = a.gid;
          }
        ]
        ++ map (g: {
          c = g;
          h = g;
        }) gids
      );
    in
    c
    // lib.optionalAttrs (needsPatch a) {
      entrypoint = "/bin/sh";
      cmd = [ "${patchDir}/start.sh" ] ++ (c.cmd or [ ]);
    }
    // {
      labels =
        (c.labels or { })
        // lib.optionalAttrs a.autoUpdate {
          "io.containers.autoupdate" = "registry";
        };
      extraOptions =
        (c.extraOptions or [ ])
        ++ (if a.zone == "host" then [ "--network=host" ] else [ "--network=ns:/run/netns/${name}" ])
        ++ pm.mapArgs "uidmap" uidmap
        ++ pm.mapArgs "gidmap" gidmap
        ++ map (g: "--group-add=${toString g}") gids;
      devices = (c.devices or [ ]) ++ lib.optionals a.hardening.gpu cfg.gpuDevices;
      #? the same path inside: how the app reads or writes it is decided by the flag
      volumes =
        (c.volumes or [ ])
        ++ lib.optional (needsPatch a) "${start}:${patchDir}/start.sh:ro"
        ++ lib.optional (patches != [ ]) "${lib.getExe pkgs.pkgsStatic.patch}:${patchDir}/patch:ro"
        ++ map (p: "${p.file}:${p.target}:ro") patches
        ++ lib.mapAttrsToList (p: mode: "${a.storageSources.${p}}:${storagePath p}:${mode}") a.storage;
    };
in
{
  config = {
    assertions =
      lib.concatLists (
        lib.mapAttrsToList (name: a: [
          {
            assertion = !(a.container ? ports) && !(a.container ? networks);
            message = "nas.apps.${name}: container.ports and container.networks are not allowed, use ports and the netns of the app";
          }
          {
            assertion = a.hardening.profile == "moderate" || a.hardening.profile == "off";
            message = "nas.apps.${name}: hardening.profile ${a.hardening.profile} does not apply to podman";
          }
          {
            assertion =
              !a.autoUpdate || builtins.match "(localhost|[^/]*[.:][^/]*)/.+" a.container.image != null;
            message = "nas.apps.${name}: autoUpdate requires a fully qualified image name including the registry";
          }
          {
            assertion = !(lib.elem a.containerGid (hostGids a));
            message = "nas.apps.${name}: containerGid ${toString a.containerGid} is also the gid of a host group of the app";
          }
        ]) podman
      )
      ++ patchAssertions;

    virtualisation.oci-containers.containers = lib.mapAttrs mkContainer podman;

    #? the default sysctl ping_group_range is written by crun into the netns of the app, which belongs to the initial userns: permission denied
    virtualisation.containers.containersConf.settings.containers.default_sysctls = lib.mkIf (
      podman != { }
    ) [ ];

    #? the images of the apps have short names, podman of this nixpkgs has no registries to resolve them
    virtualisation.containers.registries.settings.unqualified-search-registries =
      lib.mkIf (podman != { })
        [
          "docker.io"
        ];

    systemd.tmpfiles.rules = lib.concatMap (
      #? ":" applies only on creation: an image may open its volumes to its own users at start, a deploy must not close them again
      a: map (d: "d ${d} :0750 :${a.user} :${a.group} -") (volumeDirs a)
    ) (lib.attrValues podman);

    #? the packaged unit prunes dangling images across the whole host after each run
    systemd.timers = lib.mkIf autoUpdate {
      podman-auto-update.wantedBy = [ "timers.target" ];
    };
    systemd.services =
      lib.mapAttrs' (
        name: a:
        lib.nameValuePair "podman-${name}" (
          lib.optionalAttrs (a.zone != "host") {
            bindsTo = [ "netns-${name}.service" ];
            after = [ "netns-${name}.service" ];
          }
        )
      ) podman
      // lib.optionalAttrs autoUpdate {
        #? "-": an image held by an interrupted build must not fail the update
        podman-auto-update.serviceConfig.ExecStartPost = [
          ""
          "-${lib.getExe config.virtualisation.podman.package} image prune --force"
        ];
      };
  };
}
