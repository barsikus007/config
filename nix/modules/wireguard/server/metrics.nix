{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.services.wireguard-server;

  wg = lib.getExe pkgs.wireguard-tools;
  awg = lib.getExe pkgs.amneziawg-tools;

  # wrapper so prometheus wireguard exporter can query amneziawg interfaces via wg command
  awgWgWrapper = pkgs.writeShellScriptBin "wg" ''
    if [ "$1" = "show" ] && [[ "$2" == awg* ]]; then
      if [ "$3" = "dump" ]; then
        ${awg} "$@" | ${lib.getExe pkgs.gawk} -F'\t' -v OFS='\t' 'NR==1 { print $1, $2, $3, $NF; next } { print }'
      else
        exec ${awg} "$@"
      fi
    else
      exec ${wg} "$@"
    fi
  '';

  #? only vpn-sync can read private configs for peer names
  withPeerNames = config.users.groups ? vpn-sync;
  configFiles = lib.pipe cfg.clientInterfaces [
    builtins.attrValues
    (map (iface: iface.configFile))
    (lib.filter (f: f != null))
    lib.unique
  ];
in
{
  systemd.services.prometheus-wireguard-exporter = {
    path = lib.mkForce [
      awgWgWrapper
      pkgs.amneziawg-tools
      pkgs.wireguard-tools
    ];
    serviceConfig.SupplementaryGroups = lib.optional withPeerNames "vpn-sync";
    after = map (name: "wg-quick-${name}.service") (builtins.attrNames cfg.clientInterfaces);
    wants = map (name: "wg-quick-${name}.service") (builtins.attrNames cfg.clientInterfaces);
  };

  services.prometheus.exporters.wireguard = {
    enable = true;
    listenAddress = "127.0.0.1";
    extraFlags =
      (lib.optional (withPeerNames && configFiles != [ ]) "-n ${lib.concatStringsSep " " configFiles}")
      ++ (lib.optional (
        cfg.clientInterfaces != { }
      ) "-i ${lib.concatStringsSep " " (builtins.attrNames cfg.clientInterfaces)}");
    latestHandshakeDelay = true;
    withRemoteIp = true;
  };

  environment.etc."alloy/90-wireguard.alloy".text = /* alloy */ ''
    //? Grafana -> Dashboards -> New -> Import -> 12018
    prometheus.scrape "wireguard" {
      targets = [{
        __address__ = "127.0.0.1:${toString config.services.prometheus.exporters.wireguard.port}",
        instance    = "${config.networking.hostName}",
      }]
      forward_to      = [prometheus.remote_write.nas.receiver]
      scrape_interval = "15s"
      job_name        = "wireguard"
    }
  '';
}
