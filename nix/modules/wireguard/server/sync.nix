{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.services.wireguard-server;

  wg = lib.getExe pkgs.wireguard-tools;
  wg-quick = lib.getExe' pkgs.wireguard-tools "wg-quick";
  awg = lib.getExe pkgs.amneziawg-tools;
  awg-quick = lib.getExe' pkgs.amneziawg-tools "awg-quick";

  configFiles = lib.pipe cfg.clientInterfaces [
    builtins.attrValues
    (map (iface: iface.configFile))
    (lib.filter (f: f != null))
    lib.unique
  ];
in
{
  systemd.tmpfiles.rules =
    (map (d: "d ${d} 0750 vpn-sync vpn-sync -") (lib.unique (map (f: toString (dirOf f)) configFiles)))
    ++ (map (f: "f ${toString f} 0640 vpn-sync vpn-sync - -") configFiles);

  users.groups.vpn-sync = { };
  users.users.vpn-sync = {
    isSystemUser = true;
    group = "vpn-sync";
    shell = pkgs.bash;
    # openssh.authorizedKeys.keyFiles = [ ];
  };

  systemd.paths = lib.mapAttrs' (name: iface: {
    name = "wireguard-sync-${name}";
    value = lib.mkIf (iface.configFile != null) {
      description = "watch ${name}.conf for dynamic peer updates";
      wantedBy = [ "multi-user.target" ];
      pathConfig = {
        PathChanged = iface.configFile;
        Unit = "wireguard-sync-${name}.service";
      };
    };
  }) cfg.clientInterfaces;

  systemd.services = lib.mapAttrs' (
    name: iface:
    let
      tool = if iface.type == "amneziawg" then awg else wg;
      quickTool = if iface.type == "amneziawg" then awg-quick else wg-quick;
    in
    {
      name = "wireguard-sync-${name}";
      value = lib.mkIf (iface.configFile != null) {
        description = "live reload ${name} peers without connection drops";
        serviceConfig.Type = "oneshot";
        script = ''
          if [ ! -s ${iface.configFile} ]; then
            exit 0
          fi

          chmod 0640 ${iface.configFile} || true
          chgrp vpn-sync ${iface.configFile} || true

          if ${tool} show ${name} >/dev/null 2>&1; then
            #? syncconf would remove all peers on empty input
            stripped=$(${quickTool} strip ${iface.configFile}) || exit 1
            [ -n "$stripped" ] || exit 1
            ${tool} syncconf ${name} /dev/stdin <<< "$stripped"
          else
            ${config.systemd.package}/bin/systemctl restart wg-quick-${name}.service
          fi
        '';
      };
    }
  ) cfg.clientInterfaces;
}
