#? untrusted zone: bridge with NAT and the nas-zones filter that keeps its apps off hosts and LAN
{ lib, config, ... }:
let
  cfg = config.nas;
  zones = import ./zones.nix;
  zone = zones.untrusted;
  used = lib.any (a: a.enable && a.zone == "untrusted") (lib.attrValues cfg.apps);
in
{
  config = lib.mkIf used {
    networking.bridges.${zone.bridge}.interfaces = [ ];
    networking.interfaces.${zone.bridge}.ipv4.addresses = [
      {
        address = zone.gateway;
        inherit (zone) prefixLength;
      }
    ];
    networking.nat.enable = true;
    networking.dhcpcd.denyInterfaces = [ zone.bridge ];

    networking.nftables.tables.nas-zones = {
      family = "inet";
      content = /* nft */ ''
        chain input {
          type filter hook input priority filter - 10; policy accept;
          iifname "${zone.bridge}" ct state established,related accept
          iifname "${zone.bridge}" drop
        }
        chain forward {
          type filter hook forward priority filter - 5; policy accept;
          iifname != "${zone.bridge}" return
          ct state established,related accept
          #? br_netfilter also sends peers here. nas-access already checked both bridges after DNAT
          oifname { "${zone.bridge}", "${zones.trusted.bridge}" } accept
          #? no IPv6 routes out of the zone
          meta nfproto ipv6 drop
          ip daddr ${cfg.edge.routerIp} meta l4proto { tcp, udp } th dport 53 accept
          ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 100.64.0.0/10 } drop
        }
        #! guests share the host nix-daemon, and it runs their fixed-output builds in the host network, past the chains above
        chain output {
          type filter hook output priority filter - 5; policy accept;
          meta skgid != ${toString config.users.groups.nixbld.gid} return
          ct state established,related accept
          ip daddr ${cfg.edge.routerIp} meta l4proto { tcp, udp } th dport 53 accept
          meta nfproto ipv6 reject
          fib daddr type local reject
          ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 100.64.0.0/10 } reject
        }
      '';
    };
  };
}
