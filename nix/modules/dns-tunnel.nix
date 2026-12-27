{
  config,
  keyFile,
  lib,
  pkgs,
  ...
}@args:
let
  domain = args.domain or "a.example.com";
  containerIp = args.containerIp or "10.88.0.53";
  install = lib.getExe' pkgs.coreutils "install";

  dataDir = "/var/lib/masterdnsvpn/";
  keyPath =
    assert lib.assertMsg (lib.types.externalPath.check keyFile)
      "dns-tunnel: keyFile must be outside the Nix store";
    lib.escapeShellArg keyFile;
in
{
  networking.nftables = {
    enable = true;
    tables.dns-tunnel-redirect = {
      family = "inet";
      content = /* nft */ ''
        chain prerouting {
          type nat hook prerouting priority dstnat - 1; policy accept;
          iifname != "lo" meta l4proto { tcp, udp } th dport 53 ct mark set meta mark | 0x00001000 dnat ip to ${containerIp}:53
        }
      '';
    };
  };

  virtualisation.oci-containers.containers.masterdnsvpn = {
    image = "ghcr.io/masterking32/masterdnsvpn:latest";
    autoStart = true;
    environment = {
      DOMAIN = domain;
    };
    extraOptions = [
      "--ip=${containerIp}"
    ];
    volumes = [ "${dataDir}:/data/:rw" ];
  };

  systemd.services.${config.virtualisation.oci-containers.containers.masterdnsvpn.serviceName} = {
    #! masterdnsvpn rewrites encrypt_key.txt during startup
    preStart = lib.mkBefore ''
      ${install} --mode=0600 ${keyPath} ${dataDir}encrypt_key.txt
    '';
    serviceConfig = {
      StateDirectory = "masterdnsvpn";
      StateDirectoryMode = "0700";
    };
  };
}
