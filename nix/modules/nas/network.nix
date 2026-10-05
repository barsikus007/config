#? bridge, NAT and forwarding of the trusted zone, created while any app lives in it
{ lib, config, ... }:
let
  cfg = config.nas;
  zone = (import ./apps/zones.nix).trusted;
  used = lib.any (a: a.enable && a.zone == "trusted") (lib.attrValues cfg.apps);
in
{
  config = lib.mkIf used {
    #? create the virtual bridge device
    networking.bridges.${zone.bridge}.interfaces = [ ];

    #? assign host gateway IP on the bridge
    networking.interfaces.${zone.bridge}.ipv4.addresses = [
      {
        address = zone.gateway;
        inherit (zone) prefixLength;
      }
    ];

    #? ports.nix masquerades outbound traffic to WAN/LAN, not direct peer connections
    networking.nat.enable = true;

    #? allow bridge traffic and forwarding across namespaces and host
    networking.firewall = {
      trustedInterfaces = [ zone.bridge ];
    };

    #? dhcpcd must not try to request DHCP leases on the internal bridge or veth interfaces
    networking.dhcpcd.denyInterfaces = [
      zone.bridge
      "vb-*"
      "v-*"
    ];
  };
}
