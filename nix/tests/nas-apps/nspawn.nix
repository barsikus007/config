#? nspawn runtime and untrusted zone of the registry, evaluation only (the traffic is nas-apps-untrusted)
{
  pkgs,
  check,
  eval,
  failures,
  ...
}:
let
  inherit (pkgs) lib;
  mk = apps: (eval { nas.apps = lib.mapAttrs (_: a: { enable = true; } // a) apps; }).config;
  cfg = mk {
    a = {
      ip = 2;
      route.port = 80;
      allow = [ "u:9000" ];
      allowUsers.admin = [ 9001 ];
      ports = {
        tcp = [
          {
            host = 22222;
            app = 22;
          }
        ];
        udp = [ 5000 ];
      };
      nspawn.config = { };
    };
    u = {
      zone = "untrusted";
      ip = 2;
      allow = [ "a:80" ];
      hardening.gpu = true;
      user = "worker";
      group = "workers";
      dataDir = "/tank/apps/profile";
      nspawn.config.users.users.worker.isNormalUser = true;
    };
    v = {
      zone = "untrusted";
      nspawn.config.system.stateVersion = "26.05";
    };
  };
  routed =
    (eval {
      nas.edge.enable = true;
      nas.apps.guest = {
        enable = true;
        route.port = 9000;
        nspawn.config = { };
      };
      nas.edge.routes.console = {
        app = "guest";
        port = 9001;
      };
    }).config;
  inherit (cfg.containers) a u v;
  mount = u.bindMounts."/var/lib/u";
  worker = u.config.users.users.worker;
  failed = failures (mk {
    a.allow = [
      "u:0"
      "u:65536"
    ];
    u = {
      zone = "untrusted";
      allow = [
        "ghost:80"
        "a:http"
        "a"
        "h:80"
      ];
    };
    h = {
      zone = "host";
      allow = [ "a:80" ];
      nspawn.config = { };
    };
  });
  rejected = s: lib.any (lib.hasInfix s) failed;
in
check {
  "valid guests pass registry assertions" = failures cfg == [ ];
  "separate bridges can reuse a host number" =
    a.hostBridge == "br-srv"
    && u.hostBridge == "br-untrusted"
    && a.localAddress == "10.100.0.2/24"
    && u.localAddress == "10.100.1.2/24";
  "guest inherits the host state version unless pinned" =
    u.config.system.stateVersion == cfg.system.stateVersion && v.config.system.stateVersion == "26.05";
  "guest mounts the data dir and keeps the app account IDs" =
    mount.hostPath == "/tank/apps/profile"
    && !mount.isReadOnly
    && worker.uid == cfg.nas.apps.u.uid
    && worker.group == "workers"
    && u.config.users.groups.workers.gid == cfg.nas.apps.u.gid
    && !worker.isSystemUser
    && v.config.users.users.v.isSystemUser;
  "gpu app gets the devices, drivers and groups" =
    u.bindMounts ? "/dev/dri"
    && lib.any (d: d.node == "char-drm" && d.modifier == "rw") u.allowedDevices
    && u.config.hardware.graphics.enable
    && lib.all (g: lib.elem g worker.extraGroups) [
      "video"
      "render"
    ]
    && !v.config.hardware.graphics.enable
    && !(v.bindMounts ? "/dev/dri")
    && v.config.users.users.v.extraGroups == [ ];
  "guest opens the app ports of routes, direct clients and publications without edge" =
    let
      fw = a.config.networking.firewall;
    in
    lib.all (p: lib.elem p fw.allowedTCPPorts) [
      80
      22
      9001
    ]
    && !(lib.elem 22222 fw.allowedTCPPorts)
    && lib.elem 5000 fw.allowedUDPPorts
    && lib.elem 9000 u.config.networking.firewall.allowedTCPPorts
    && !(cfg.nas.apps ? traefik)
    && lib.hasInfix "10.100.0.2 . 10.100.1.2 . 9000" cfg.networking.nftables.tables.nas-access.content;
  "a second edge route also opens its guest port" =
    lib.all (p: lib.elem p routed.containers.guest.config.networking.firewall.allowedTCPPorts)
      [
        9000
        9001
      ];
  "routed IPv6 is dropped" =
    lib.hasInfix "meta nfproto ipv6 drop" cfg.networking.nftables.tables.nas-zones.content;
  "no untrusted app, no zone" = !((mk { }).networking.nftables.tables ? nas-zones);
  "out of range ports in trusted" = rejected "u:0" && rejected "u:65536";
  "unknown app, bad port, bare name and host target" = lib.all rejected [
    "ghost:80"
    "a:http"
    "\"a\""
    "h:80"
  ];
  "host guest" = rejected "nas.apps.h: nspawn";
}
