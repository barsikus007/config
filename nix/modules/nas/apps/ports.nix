#? inbound ports of the apps: DNAT from the host address, direct clients and Traefik backends
{ lib, config, ... }:
let
  cfg = config.nas;
  enabled = lib.filterAttrs (_: a: a.enable) cfg.apps;
  bridged = lib.filterAttrs (_: a: a.zone != "host") enabled;
  zones = import ./zones.nix;
  bridges = ''{ "${zones.trusted.bridge}", "${zones.untrusted.bridge}" }'';
  fw = config.networking.firewall;
  #? a port of the host itself: the DNAT would silently take it away from the host service
  hostTaken =
    proto: p:
    lib.elem p fw."allowed${proto}Ports"
    || lib.any (r: r.from <= p && p <= r.to) fw."allowed${proto}PortRanges";
  collect = f: attrs: lib.concatLists (lib.mapAttrsToList f attrs);
  elements = xs: lib.concatStringsSep ", " (lib.unique xs);
  match =
    field: xs: verdict:
    lib.optionalString (xs != [ ]) "${field} { ${elements xs} } ${verdict}";

  #? one entry per port: the key tells apart two apps claiming the same host port
  entries = collect (
    name: a:
    lib.concatMap
      (
        proto:
        map (
          p:
          let
            host = p.host or p;
            port = p.app or p;
          in
          {
            inherit
              name
              proto
              host
              port
              ;
            key = "${proto}/${toString host}";
            rule = "fib daddr type local ${proto} dport ${toString host} dnat to ${a.address}:${toString port}";
          }
        ) a.ports.${proto}
      )
      [
        "tcp"
        "udp"
      ]
  ) bridged;
  published = proto: lib.filter (e: e.proto == proto) entries;
  fromOutside =
    proto:
    match "ct status dnat ct original proto-dst . ip daddr . ${proto} dport" (map (
      e: "${toString e.host} . ${bridged.${e.name}.address} . ${toString e.port}"
    ) (published proto)) "accept";

  #? "app:port" -> enabled bridge destination, never a loopback address in the caller's own netns
  parse =
    source: entry:
    let
      parts = builtins.match "([^:]+):([1-9][0-9]{0,4})" entry;
      app = lib.head parts;
      port = lib.toInt (lib.last parts);
    in
    {
      inherit
        source
        entry
        app
        port
        ;
      valid = parts != null && bridged ? ${app} && port <= 65535;
    };
  requests = collect (name: a: map (parse name) a.allow) enabled;
  clients = lib.filter (c: c.valid) requests;
  endpoint = c: "${enabled.${c.app}.address} . ${toString c.port}";
  #? allow is matched after DNAT, so one entry covers the app address and its published host port
  peers = lib.filter (c: bridged ? ${c.source}) clients;
  fromApps = match "ip saddr . ip daddr . tcp dport" (map (
    c: "${bridged.${c.source}.address} . ${endpoint c}"
  ) peers) "accept";

  routes = lib.optionalAttrs cfg.edge.enable cfg.edge.routes;
  backends = lib.filter (r: r.port != null && enabled ? ${r.app}) (lib.attrValues routes);
  uid = user: config.users.users.${user}.uid or null;
  #? Alloy probes the same backends Traefik serves, see services/logging.nix
  routeClients = [ enabled.traefik.user ] ++ lib.optional (enabled ? prometheus) enabled.alloy.user;
  hostClients =
    lib.concatMap (
      r:
      map (user: {
        inherit (r) app port;
        inherit user;
      }) routeClients
    ) backends
    ++ map (c: c // { user = enabled.${c.source}.user; }) (
      lib.filter (c: !(bridged ? ${c.source})) clients
    )
    ++ collect (
      app: a:
      collect (
        user:
        map (port: {
          inherit app user port;
        })
      ) a.allowUsers
    ) enabled;
  fromHost = match "meta skuid . ip daddr . tcp dport" (map (
    c: "${toString (uid c.user)} . ${endpoint c}"
  ) hostClients) "accept";
  #? host apps share the network: restrict only the loopback sockets named by routes or allowUsers
  local = lib.filter (c: !(bridged ? ${c.app})) hostClients;
  loopback = match "ip daddr . tcp dport" (map endpoint local) "drop";
  protectedUnits = lib.concatMap (
    name: if enabled.${name}.container != null then [ "podman-${name}" ] else enabled.${name}.units
  ) (lib.unique (map (c: c.app) local));

  #? nspawn hashes long names instead of truncating them like lib/netns.nix
  knownVeth =
    name: a:
    let
      guest = config.containers.${name};
      zone = zones.${a.zone};
    in
    builtins.match "[a-zA-Z0-9._-]+" name != null
    && (
      a.nspawn == null
      || (
        builtins.stringLength name <= 12
        && guest.privateNetwork
        && guest.hostBridge == zone.bridge
        && guest.localAddress == "${a.address}/${toString zone.prefixLength}"
      )
    );
  interfaces = lib.mapAttrsToList (
    name: a: ''"vb-${builtins.substring 0 12 name}" . ${a.address}''
  ) bridged;
in
{
  assertions =
    lib.mapAttrsToList (name: a: {
      assertion = a.ports.tcp == [ ] && a.ports.udp == [ ];
      message = "nas.apps.${name}: ports are for apps behind a netns, an app in the host zone opens its own ports in the firewall";
    }) (lib.filterAttrs (_: a: a.zone == "host") enabled)
    ++ lib.mapAttrsToList (key: es: {
      assertion = builtins.length es == 1;
      message = "nas.apps: ${
        lib.concatStringsSep ", " (map (e: e.name) es)
      } publish the same port ${key}";
    }) (lib.groupBy (e: e.key) entries)
    ++ map (e: {
      assertion = !(hostTaken (lib.toUpper e.proto) e.host);
      message = "nas.apps.${e.name}: port ${toString e.host}/${e.proto} is a port of the host firewall, the DNAT would take it from the host";
    }) entries
    ++ lib.mapAttrsToList (name: r: {
      assertion = (r.port == null) != (r.target == null) && (r.port == null || enabled ? ${r.app});
      message = "nas.apps: route ${name} needs exactly one of port on an enabled app and target";
    }) routes
    ++ lib.mapAttrsToList (name: a: {
      assertion = knownVeth name a;
      message = "nas.apps.${name}: need a predictable bridge veth (nspawn names: at most 12 bytes)";
    }) bridged
    ++ map (c: {
      assertion = c.valid;
      message = ''nas.apps.${c.source}.allow: "${c.entry}" is not <enabled bridge app>:<port 1-65535>'';
    }) requests
    ++ map (c: {
      assertion = uid c.user != null;
      message = "nas.apps.${c.app}: allowUsers needs a fixed UID for ${c.user}";
    }) hostClients
    ++ [
      {
        assertion = (bridged == { } && local == [ ]) || config.networking.nftables.enable;
        message = "nas.apps: app isolation needs networking.nftables.enable";
      }
    ];

  systemd.services = lib.genAttrs protectedUnits (_: {
    requires = [ "nftables.service" ];
    after = [ "nftables.service" ];
  });

  containers = lib.mapAttrs (
    name: a:
    let
      ports = proto: map (e: e.port) (lib.filter (e: e.name == name) (published proto));
      direct = lib.filter (c: c.app == name) (peers ++ hostClients);
    in
    {
      config.networking.firewall = {
        allowedTCPPorts = lib.unique (
          lib.optional (a.route != null && a.route.port != null) a.route.port
          ++ map (c: c.port) direct
          ++ ports "tcp"
        );
        allowedUDPPorts = ports "udp";
      };
    }
  ) (lib.filterAttrs (_: a: a.nspawn != null) bridged);

  #? forward sees both bridge ports, including traffic that never enters the IP stack
  networking.nftables.tables.nas-bridge = lib.mkIf (bridged != { }) {
    family = "bridge";
    content = /* nft */ ''
      set endpoints {
        type ifname . ipv4_addr
        elements = { ${elements interfaces} }
      }
      chain prerouting {
        type filter hook prerouting priority -300; policy accept;
        meta ibrname ${bridges} jump source
      }
      chain source {
        iifname . ip saddr @endpoints accept
        iifname . arp saddr ip @endpoints accept
        arp operation request arp saddr ip 0.0.0.0 accept
        drop
      }
      chain forward {
        type filter hook forward priority filter; policy accept;
        meta ibrname ${bridges} jump peers
      }
      chain peers {
        ether type arp accept
        ct state established,related accept
        ${fromApps}
        drop
      }
      chain postrouting {
        type filter hook postrouting priority 0; policy accept;
        meta obrname ${bridges} oifname . ip daddr != @endpoints drop
      }
    '';
  };

  #? a separate table: filterForward would put a drop policy on the whole forward hook and hit docker
  networking.nftables.tables.nas-access = lib.mkIf (bridged != { } || local != [ ]) {
    family = "inet";
    content = /* nft */ ''
      chain forward {
        type filter hook forward priority filter - 10; policy accept;
        oifname ${bridges} jump to_apps
      }
      chain to_apps {
        ct state established,related accept
        iifname ${bridges} jump peers
        ${fromOutside "tcp"}
        ${fromOutside "udp"}
        drop
      }
      chain peers {
        ${fromApps}
        drop
      }
      chain input {
        type filter hook input priority filter - 10; policy accept;
        ${lib.optionalString (local != [ ]) ''iifname != "lo" ${loopback}''}
      }
      chain output {
        type filter hook output priority filter; policy accept;
        #? ACKs can lack a socket owner, so check the UID only for new connections
        ct state established,related accept
        ${fromHost}
        oifname ${bridges} drop
        ${loopback}
      }
    '';
  };

  networking.nftables.tables.nas-ports = lib.mkIf (bridged != { }) {
    family = "ip";
    content = /* nft */ ''
      chain prerouting {
        type nat hook prerouting priority dstnat; policy accept;
        ${lib.concatMapStringsSep "\n  " (e: e.rule) entries}
      }
      chain postrouting {
        type nat hook postrouting priority srcnat; policy accept;
        #? br_netfilter sends peers here too. keep their source IP unless DNAT needs the reply via the gateway
        iifname ${bridges} oifname != ${bridges} masquerade
        iifname ${bridges} ct status dnat masquerade
      }
    '';
  };
}
