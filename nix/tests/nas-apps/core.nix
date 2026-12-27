#? registry contract of nas.apps: hosts, account, traefik route, secrets, address clash
{
  check,
  eval,
  failures,
  pkgs,
  ...
}:
let
  inherit (pkgs) lib;
  system = eval {
    imports = [ ../../modules/nas/services/portal.nix ];
    #? stand-in for sops-nix: the registry only declares secrets, files are made by the real module
    options.sops.secrets = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }: {
            freeformType = lib.types.attrsOf lib.types.anything;
            options.path = lib.mkOption { default = "/run/secrets/${name}"; };
          }
        )
      );
      default = { };
    };
    config = {
      #? a module that fixes its own uid wins over the registry formula
      users.users.m.uid = 555;
      users.groups.g.gid = 700;
      systemd.services = {
        a.serviceConfig = {
          DynamicUser = "no";
          StateDirectory = "public-a";
        };
        c.serviceConfig = {
          DynamicUser = true;
          User = "different-user";
          StateDirectory = "unmanaged-c";
        };
        m.serviceConfig = {
          DynamicUser = true;
          Group = "g";
          StateDirectory = "unmanaged-m";
        };
        s.serviceConfig = {
          DynamicUser = true;
          StateDirectory = "state-s logs-s";
          StateDirectoryMode = "0750";
        };
        s-worker.serviceConfig = {
          DynamicUser = "yes";
          StateDirectory = [
            "state-worker"
            "subdir/.cache"
          ];
        };
      };
      nas.edge.enable = true;
      nas.edge.routes.console = {
        app = "a";
        port = 9001;
        authelia = false;
      };
      nas.edge.routes.notes = {
        subdomain = "wiki";
        target = "http://127.0.0.1:8080";
        portal = {
          section = "media";
          order = 10;
          icon = "book";
        };
      };
      nas.apps = {
        portal.enable = true;
        a = {
          enable = true;
          route.port = 80;
          route.aliases = [ "b" ];
          allowUsers.admin = [ 9001 ];
          route.portal.section = "media";
          secrets = [ "k" ];
        };
        c = {
          enable = true;
          dataDir = null;
          secrets = [ "k" ];
        };
        a-b = {
          enable = true;
          allow = [ "a:9001" ];
          container.image = "docker.io/example/web:latest";
          container.labels.test = "keep";
          storage.d = "rw";
          #? podman makes no mount sources: the ones under the data dir written with a slash are directories of the app
          container.volumes = [
            "/tank/apps/a-b/cache/:/cache/"
            "/tank/apps/a-b/:/data/:ro"
            "/tank/apps/a-b/users.json:/users.json"
            "/etc/x/:/x/"
          ];
        };
        s = {
          enable = true;
          ip = 15;
          units = [
            "s"
            "s-worker"
          ];
          storage.d = "rw";
          storage.m = "ro";
          groups = [ "g" ];
          hardening.gpu = true;
        };
        m = {
          enable = true;
          zone = "host";
          route.port = 80;
          route.transport = "long-timeout@file";
        };
        off = {
          ip = 53;
          route.port = 80;
          route.portal.section = "storage";
        };
      };
    };
  };
  cfg = system.config;
  inherit (cfg.systemd) services;
  inherit (cfg.nas) apps;
  registry = builtins.fromJSON cfg.environment.etc."nas/apps.json".text;
  http = cfg.services.traefik.dynamicConfigOptions.http;
  inherit (cfg.networking.nftables) tables;
  bridgeRules = tables.nas-bridge.content;
  access = tables.nas-access.content;
  sections = builtins.fromJSON cfg.services.nginx.virtualHosts.portal.locations."/".root.tabs;
  media = (lib.head sections).items;
  rules = cfg.systemd.tmpfiles.rules;
  web = cfg.virtualisation.oci-containers.containers.a-b;
  extra = changes: (system.extendModules { modules = [ { nas.apps = changes; } ]; }).config;
  withB = (extra { b.enable = true; }).nas.apps;
  manual = extra {
    a-b.autoUpdate = false;
    pinned.enable = true;
    pinned.container.image = "docker.io/example/web:1.0";
    local.enable = true;
    local.container.image = "web:latest";
    local.container.imageFile = pkgs.emptyFile;
  };
  invalid = lib.mapAttrs (_: attrs: { enable = true; } // attrs);
  failed = failures (
    extra (invalid {
      influxdb = { };
      app774 = { };
      d1.ip = 30;
      d2.ip = 30;
      both = {
        container = { };
        nspawn = { };
      };
      gw.ip = 1;
      t1.user = "shared";
      t2.user = "shared";
      #? a podman app that tries to own its network and its sandbox
      a-b.hardening.profile = "strict";
      a-b.container.ports = [ "80:80" ];
      #? 443 is the port of traefik on the host
      a.ports.tcp = [ 443 ];
      a.allow = [ "off:80" ];
      a.allowUsers.missing = [ 80 ];
      c.route = {
        target = "http://127.0.0.1:8080";
        port = 8080;
      };
      m.ports.tcp = [ 80 ];
      #? the same first 12 characters give the same veth name
      veth-long-ab1 = {
        route.port = 7001;
        nspawn = { };
      };
      veth-long-ab2 = { };
    })
  );
  rejects = subject: reason: lib.any (m: lib.hasInfix subject m && lib.hasInfix reason m) failed;
in
check {
  "valid apps pass registry assertions" = failures cfg == [ ];
  "a new app keeps existing addresses and accounts" =
    apps.a.address == "10.100.0.4"
    && apps.a.uid == 20004
    && withB.b.address == "10.100.0.188"
    && lib.all (n: withB.${n}.address == apps.${n}.address && withB.${n}.uid == apps.${n}.uid) [
      "a"
      "c"
    ];
  "host app uses its fixed uid without a netns" = apps.m.uid == 555 && registry.m.units == [ "m" ];
  "disabled apps keep their IDs but publish nothing" =
    apps.off.uid == 20053
    && apps.off.gid == 20053
    && !(registry ? off)
    && !(http.routers ? off)
    && !(cfg.networking.hosts ? "10.100.0.53");
  "aliases use the same protected backend" =
    http.routers.a.rule == "Host(`a.nas.local`) || Host(`b.nas.local`)"
    && http.routers.a.middlewares == [ "authelia@file" ]
    && (lib.head http.services.a.loadBalancer.servers).url == "http://a:80"
    && registry.a.url == "https://a.nas.local";
  "all bridge apps need a matching interface and IP, even without a route" =
    tables.nas-bridge.family == "bridge"
    && lib.hasInfix ''"vb-c" . ${apps.c.address}'' bridgeRules
    && !lib.hasInfix ''"vb-off"'' bridgeRules
    && lib.hasInfix "iifname . ip saddr @endpoints" bridgeRules
    && lib.elem "nftables.service" services.netns-c.requires;
  "Traefik gets only the registered backend sockets" =
    tables.nas-access.family == "inet"
    && lib.all (a: lib.hasInfix "${toString apps.traefik.uid} . ${a.address} . 80" access) [
      apps.a
      apps.m
    ]
    && !lib.hasInfix "127.0.0.1 . 8080" access
    && !lib.hasInfix apps.c.address access;
  "a second port uses its app, not the route name or Authelia setting" =
    http.routers.console.middlewares == [ ]
    && (lib.head http.services.console.loadBalancer.servers).url == "http://a:9001"
    && lib.hasInfix "${toString apps.traefik.uid} . ${apps.a.address} . 9001" access
    && lib.hasInfix "1000 . ${apps.a.address} . 9001" access
    && lib.all (lib.hasInfix "${apps.a-b.address} . ${apps.a.address} . 9001") [
      bridgeRules
      access
    ];
  "ports explicitly publish the destination after DNAT, independent of routes" =
    let
      direct = extra {
        c.ports.tcp = [
          {
            host = 9080;
            app = 8080;
          }
        ];
      };
      inherit (direct.networking.nftables) tables;
    in
    failures direct == [ ]
    && lib.hasInfix "tcp dport 9080 dnat to ${apps.c.address}:8080" tables.nas-ports.content
    && lib.hasInfix "9080 . ${apps.c.address} . 8080" tables.nas-access.content
    && lib.hasInfix "ct status dnat ct original proto-dst" tables.nas-access.content;
  "transport only applies to its route" =
    http.services.m.loadBalancer.serversTransport == "long-timeout@file"
    && !(http.services.a.loadBalancer ? serversTransport);
  "an app without a route has no URL or router" =
    registry.c.url == null && !(http.routers ? c) && !(http.services ? c);
  "portal skips disabled apps, unlisted routes and empty sections" =
    map (s: s.name) sections == [
      "Media & Downloads"
      "Monitoring & Admin"
    ]
    &&
      map (t: t.key) media == [
        "notes"
        "a"
      ];
  "portal uses public URLs, one tab per route and optional icons" =
    cfg.nas.edge.routes.portal.url == "https://nas.local"
    &&
      map (t: t.url) media == [
        "https://wiki.nas.local"
        registry.a.url
      ]
    &&
      map (t: t.icon) media == [
        "book"
        null
      ]
    && (lib.last media).name == "A";
  "portal status uses the registry address and a fixed query only when Prometheus is enabled" =
    let
      monitored =
        (system.extendModules {
          modules = [
            {
              nas.apps.prometheus = {
                enable = true;
                ip = 33;
              };
              services.prometheus.port = 19090;
            }
          ];
        }).config;
      status = monitored.services.nginx.virtualHosts.portal.locations."= /status.json";
    in
    !(cfg.services.nginx.virtualHosts.portal.locations ? "= /status.json")
    && monitored.nas.apps.portal.allow == [ "prometheus:19090" ]
    && status.proxyPass == "http://10.100.0.33:19090/api/v1/query?query=nas_app_down"
    && lib.hasInfix ''set $args "";'' status.extraConfig;
  "shared secret is one file per app" =
    let
      inherit (cfg.sops) secrets;
    in
    secrets."nas-apps/a/k".owner == "a"
    && secrets."nas-apps/c/k".owner == "c"
    && secrets."nas-apps/a/k".path != secrets."nas-apps/c/k".path
    && secrets."nas-apps/a/k".key == "hosts/NAS/nas/k";
  "native workers share the app slice and namespace" =
    lib.all (n: services.${n}.serviceConfig.Slice == "nas-s.slice" && lib.elem n registry.s.units) [
      "s"
      "s-worker"
      "netns-s"
      "nas-storage-s"
    ]
    && services.s-worker.serviceConfig.NetworkNamespacePath == "/run/netns/s"
    && lib.elem "netns-s.service" services.s-worker.bindsTo
    && services.s-worker.serviceConfig.User == "s";
  "native apps can skip their state directory" =
    services.c.serviceConfig.ReadWritePaths == [ ]
    && (extra { c.hardening.profile = "strict"; }).systemd.services.c.serviceConfig.BindPaths == [ ]
    && !lib.any (lib.hasPrefix "d /tank/apps/c ") rules
    && lib.elem "d /tank/apps/s 0750 s s -" rules;
  "Podman and nspawn need a dataDir" =
    let
      invalidDirs =
        (extra {
          a-b.dataDir = null;
          guest = {
            enable = true;
            nspawn = { };
            dataDir = null;
          };
        }).nas.apps;
    in
    lib.all (a: !(builtins.tryEval a.dataDir).success) [
      invalidDirs.a-b
      invalidDirs.guest
    ];
  "DynamicUser state uses the fixed app owner only when created" =
    lib.sort builtins.lessThan (lib.filter (lib.hasPrefix "d /var/lib/private/") rules) == [
      "d /var/lib/private/logs-s :0750 :s :s -"
      "d /var/lib/private/state-s :0750 :s :s -"
      "d /var/lib/private/state-worker :0755 :s :s -"
      "d /var/lib/private/subdir/.cache :0755 :s :s -"
    ];
  "strict writers need no storage group, readers keep the configured group" =
    let
      units =
        (eval {
          nas.group = "g";
          users.groups.g.gid = 700;
          nas.apps.writer = {
            enable = true;
            storage.d = "rw";
            hardening.profile = "strict";
          };
          nas.apps.reader = {
            enable = true;
            storage.m = "ro";
            hardening.profile = "strict";
          };
        }).config.systemd.services;
    in
    units.writer.serviceConfig.SupplementaryGroups == [ ]
    && units.writer.serviceConfig.PrivateUsers
    && units.reader.serviceConfig.SupplementaryGroups == [ "g" ]
    && !units.reader.serviceConfig.PrivateUsers;
  "mixed storage maps the writer and keeps the reader and GPU groups" =
    let
      sc = services.s.serviceConfig;
    in
    lib.all (g: lib.elem g sc.SupplementaryGroups) [
      "g"
      "users"
      "video"
      "render"
    ]
    && sc.UMask == "0022"
    && sc.ReadWritePaths == [ "/tank/apps/s" ]
    && sc.ReadOnlyPaths == [ "/tank/storage/m" ]
    && lib.hasInfix "u:1000:20015:1 g:100:20015:1" services.nas-storage-s.script
    && lib.elem "d /tank/storage/d :0755 :admin :users -" rules;
  "escaped slice includes the container, network and mounts" =
    lib.elem "--cgroup-parent=nas-a\\x2db.slice" web.extraOptions
    && lib.all (n: services.${n}.serviceConfig.Slice == "nas-a\\x2db.slice") [
      "podman-a-b"
      "netns-a-b"
      "nas-storage-a-b"
    ];
  "only directory sources under dataDir get tmpfiles rules" =
    lib.elem "d /tank/apps/a-b/cache :0750 :a-b :a-b -" rules
    && !lib.any (r: lib.hasPrefix "d /etc/x" r || lib.hasPrefix "d /tank/apps/a-b/users.json" r) rules
    && lib.length (lib.filter (lib.hasPrefix "d /tank/apps/a-b ") rules) == 1;
  "auto-update preserves other labels and enables the packaged timer" =
    web.labels.test == "keep"
    && web.labels."io.containers.autoupdate" == "registry"
    && lib.elem "timers.target" cfg.systemd.timers.podman-auto-update.wantedBy;
  "a failed image cleanup does not fail auto-update" =
    let
      post = services.podman-auto-update.serviceConfig.ExecStartPost;
    in
    lib.length post == 2 && lib.head post == "" && lib.hasPrefix "-/" (lib.last post);
  "pinned and local images do not keep auto-update active after opt-out" =
    !manual.nas.apps.pinned.autoUpdate
    && !manual.nas.apps.local.autoUpdate
    && !(manual.systemd.timers ? podman-auto-update)
    && !(manual.systemd.services ? podman-auto-update)
    && manual.virtualisation.oci-containers.containers.a-b.labels == { test = "keep"; };
  "explicit address clash" = rejects "d1, d2" "trusted/30";
  "hash collision" = rejects "app774, influxdb" "trusted/175";
  "one runtime per app" = rejects "nas.apps.both" "mutually exclusive";
  "gateway address" = rejects "nas.apps.gw" "gateway";
  "one account per app" = rejects "t1, t2" "shared";
  "podman ports" = rejects "nas.apps.a-b" "container.ports";
  "podman sandbox profile" = rejects "nas.apps.a-b" "hardening.profile";
  "host firewall port" = rejects "nas.apps.a:" "443";
  "host zone forwards" = rejects "nas.apps.m:" "ports";
  "disabled destination" = rejects "nas.apps.a.allow" "off:80";
  "unknown host account" = rejects "nas.apps.a:" "allowUsers";
  "port and target are mutually exclusive" = rejects "route c " "exactly one";
  "nspawn would hash a bridge veth name" = rejects "nas.apps.veth-long-ab1:" "predictable";
  "truncated veth names" = rejects "veth-long-ab1, veth-long-ab2" "veth name";
}
