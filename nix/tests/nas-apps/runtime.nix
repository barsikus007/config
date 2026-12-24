#? container runtime of the NAS: podman everywhere, docker only for Nextcloud AIO, both bridges wait for nftables
{
  lib,
  cfg,
  check,
  ...
}:
let
  inherit (cfg.systemd) services;
  apps = lib.filterAttrs (_: a: a.enable) cfg.nas.apps;
  registry = builtins.fromJSON cfg.environment.etc."nas/apps.json".text;
  inherit (cfg.virtualisation.oci-containers) backend containers;
  ha = cfg.services.home-assistant;
  storage = cfg.fileSystems."/var/lib/containers" or { };
  persisted = lib.concatMap (p: map (d: d.directory or d) p.directories) (
    lib.attrValues cfg.environment.persistence
  );
  #? docker-prune belongs to the docker module itself
  needsDocker = n: lib.elem "docker.service" (services.${n}.requires ++ services.${n}.bindsTo);
  dockerUnits = lib.filter (n: n != "docker-prune" && needsDocker n) (lib.attrNames services);

  #? every enabled app of the NAS runs as its own account, never as nas.user:
  #? native units by User, podman containers by the uid map of their root
  appChecks =
    name: a:
    let
      entry = registry.${name};
      #? browser uses a netns, the nspawn guests attach their own veth to the same bridge
      net = services.${if a.nspawn != null then "container@${name}" else "netns-${name}"};
      bridge = if a.zone == "untrusted" then "br-untrusted" else "br-srv";
      waitsFor = service: u: lib.elem u service.requires && lib.elem u service.after;
      routed = a.route != null && a.route.port != null;
      networkUnits =
        if a.zone != "host" then
          [ net ]
        else if a.container != null then
          [ services."podman-${name}" ]
        else
          map (u: services.${u}) a.units;
      c = containers.${name};
      maps =
        kind: inner: outer:
        lib.elem "--${kind}map=${toString inner}:${toString outer}:1" c.extraOptions;
    in
    {
      "${name}: runs as nas.user" = a.user != cfg.nas.user;
      "${name}: missing host entry" = lib.elem name (cfg.networking.hosts.${a.address} or [ ]);
      "${name}: unit outside its slice" = lib.all (
        u: services.${u}.serviceConfig.Slice == entry.slice
      ) entry.units;
      "${name}: missing bridge dependency" =
        a.zone == "host"
        || cfg.networking.useNetworkd
        || waitsFor net "network-addresses-${bridge}.service";
      "${name}: bridged apps and host backends must wait for nftables" =
        (a.zone == "host" && !routed) || lib.all (u: waitsFor u "nftables.service") networkUnits;
      "${name}: route missing from Traefik permissions" =
        !routed
        || lib.hasInfix "${toString apps.traefik.uid} . ${a.address} . ${toString a.route.port}" cfg.networking.nftables.tables.nas-access.content;
      "${name}: wrong service account" =
        a.container != null
        || a.nspawn != null
        || lib.all (u: services.${u}.serviceConfig.User == a.user) a.units;
    }
    // lib.optionalAttrs (a.container != null) {
      "${name}: wrong container account" =
        maps "uid" a.containerUid a.uid && maps "gid" a.containerGid a.gid;
      "${name}: wrong auto-update label" =
        ((c.labels."io.containers.autoupdate" or null) == "registry") == a.autoUpdate;
    };
  inherit (services) scrutiny;
  influxEnv = "${apps.scrutiny.dataDir}/influx.env";
  influx = cfg.services.scrutiny.settings.web.influxdb;
  serverEnv = containers.influxdb.environment;
in
check (
  lib.concatMapAttrs appChecks apps
  // {
    "registry differs from enabled apps" = lib.attrNames registry == lib.attrNames apps;
    "only declared NAS accounts reach app ports directly" =
      lib.filterAttrs (_: users: users != { }) (lib.mapAttrs (_: a: a.allowUsers) apps) == {
        browser-node.${cfg.nas.user} = [ cfg.nas.browser-node.mcpPort ];
        home-assistant.${cfg.nas.user} = [ 8123 ];
        omniroute.${cfg.nas.user} = [ 20128 ];
        scrutiny.root = [ 8080 ];
        syncthing.${services.syncthing-init.serviceConfig.User} = [ 8384 ];
      };
    "more than one document in services.prometheus.rules, Prometheus drops the rest" =
      lib.length cfg.services.prometheus.rules <= 1;
    "Loki has three direct clients and no published port" =
      lib.attrNames (lib.filterAttrs (_: a: lib.elem "loki:3100" a.allow) apps) == [
        "alloy"
        "crowdsec"
        "grafana"
      ]
      && apps.loki.ports.tcp == [ ]
      && apps.loki.route == null;
    "Alloy keeps its state and sends logs under the registered UID" =
      let
        sc = services.alloy.serviceConfig;
      in
      apps.alloy.zone == "host"
      && apps.alloy.dataDir == null
      && sc.DynamicUser
      && sc.StateDirectory == "alloy"
      && sc.UMask == "0022"
      && lib.elem "systemd-journal" sc.SupplementaryGroups
      && lib.elem "docker" sc.SupplementaryGroups
      && lib.hasInfix "${toString apps.alloy.uid} . ${apps.loki.address} . 3100" cfg.networking.nftables.tables.nas-access.content;
    "Alloy sends host metrics directly to Prometheus under the registered UID" =
      let
        etc = cfg.environment.etc;
        port = toString cfg.services.prometheus.port;
        sender = etc."alloy/10-sender.alloy".text;
      in
      lib.hasInfix ''prometheus.exporter.unix "node"'' etc."alloy/00-base.alloy".text
      && lib.hasInfix ''host = "${cfg.networking.hostName}"'' sender
      && lib.hasInfix "http://prometheus:${port}/api/v1/write" sender
      && lib.hasInfix "${toString apps.alloy.uid} . ${apps.prometheus.address} . ${port}" cfg.networking.nftables.tables.nas-access.content;
    "Alloy probes CrowdSec and every Traefik backend under the registered UID" =
      let
        probes = cfg.environment.etc."alloy/20-app-probes.alloy".text;
      in
      lib.all (
        name:
        let
          r = cfg.nas.edge.routes.${name};
        in
        lib.hasInfix ''app = "${name}"'' probes
        && (
          r.port == null
          || lib.hasInfix "${toString apps.alloy.uid} . ${apps.${r.app}.address} . ${toString r.port}" cfg.networking.nftables.tables.nas-access.content
        )
      ) (lib.attrNames cfg.nas.edge.routes)
      && lib.hasInfix "http://crowdsec:8080/health" probes
      && lib.elem "crowdsec:8080" apps.alloy.allow;
    "direct clients can reach LDAP, monitoring and Immich" =
      lib.all (name: lib.elem "lldap:3890" apps.${name}.allow) [
        "authelia"
        "gitlab"
        "jellyfin"
      ]
      && lib.elem "immich:2283" apps.immich-album-creator.allow
      && lib.elem "immich-ml:3003" apps.immich.allow == (cfg.nas.immich.hwaccelMl == "rocm")
      && lib.elem "influxdb:8086" apps.scrutiny.allow
      && lib.elem "crowdsec:8080" apps.traefik.allow
      && lib.elem "prometheus:9090" apps.grafana.allow;
    "Hermes keeps OmniRoute and the browser MCP port separate from the protected dashboards" =
      apps.hermes.allow == [
        "omniroute:20128"
        "browser-node:${toString cfg.nas.browser-node.mcpPort}"
      ]
      && apps.omniroute.route == null
      && lib.elem 20128 apps.omniroute.ports.tcp
      && cfg.nas.browser-node.mcpPort != apps.browser-node.route.port;
    "Podman storage must use its own dataset" =
      storage.device == "zroot/podman"
      && storage.fsType == "zfs"
      && !lib.elem "/var/lib/containers" persisted;
    "only Nextcloud AIO depends on Docker" =
      backend == "podman" && dockerUnits == [ "nextcloud-aio-mastercontainer" ];
    "AIO mastercontainer starts on its own network" =
      lib.hasInfix "--network nextcloud-aio " services.nextcloud-aio-mastercontainer.serviceConfig.ExecStart;
    "short image names resolve on Docker Hub" =
      lib.elem "docker.io" cfg.virtualisation.containers.registries.settings.unqualified-search-registries;
    "native Home Assistant must keep the existing configuration.yaml" =
      ha.enable
      && ha.config == null
      && ha.configDir == apps.home-assistant.dataDir
      && registry.home-assistant.runtime == "native";
    "Glances needs no state directory" =
      apps.glances.dataDir == null
      && !lib.any (lib.hasPrefix "d ${cfg.nas.appdataDir}/glances ") cfg.systemd.tmpfiles.rules;
    "Glances must see host interfaces" =
      apps.glances.zone == "host"
      && !(services.glances.serviceConfig ? NetworkNamespacePath)
      && !(services.glances.serviceConfig.PrivateNetwork or false);
    "Glances must listen only on its loopback address" =
      lib.hasPrefix "127." apps.glances.address
      &&
        cfg.services.glances.extraArgs == [
          "--webserver"
          "--bind"
          apps.glances.address
          "--disable-autodiscover"
        ];
    "TubeSync must preserve download permissions on startup" =
      containers.tubesync.environment.TUBESYNC_RESET_DOWNLOAD_DIR == "False"
      && lib.elem "${apps.tubesync.storageSources."downloads/media/youtube"}/:/downloads/" containers.tubesync.volumes;
    #? scrutiny is a tenant of the shared influxdb app: the host services.influxdb2 stays free
    "Scrutiny uses the shared InfluxDB" =
      !cfg.services.influxdb2.enable
      && apps.influxdb.enable
      && influx.host == "influxdb"
      && influx.port == 8086
      && influx.org == "scrutiny"
      && influx.bucket == "metrics";
    "InfluxDB must not expose the UI, metrics or pprof" =
      serverEnv.INFLUXD_UI_DISABLED == "true"
      && serverEnv.INFLUXD_METRICS_DISABLED == "true"
      && serverEnv.INFLUXD_PPROF_DISABLED == "true";
    "Scrutiny reads its token only at runtime" =
      influx.token == null
      && !(scrutiny.environment ? SCRUTINY_WEB_INFLUXDB_TOKEN)
      && scrutiny.serviceConfig.EnvironmentFile == influxEnv
      && scrutiny.unitConfig.ConditionFileNotEmpty == influxEnv
      && services.scrutiny-collector.unitConfig.ConditionFileNotEmpty == influxEnv;
  }
)
