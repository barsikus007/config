{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.services.wireguard-ui;
  iface = config.networking.wg-quick.interfaces.${cfg.interface} or { };
  watchConfig = (iface.configFile or null) != null;
  configFile =
    if watchConfig then
      iface.configFile
    else
      "${lib.removeSuffix "/" cfg.configDir}/${cfg.interface}.conf";
  reloadTool = lib.getExe cfg.tools;
in
{
  options.services.wireguard-ui = {
    enable = lib.mkEnableOption "wireguard-ui";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.wireguard-ui;
      defaultText = lib.literalExpression "pkgs.wireguard-ui";
      description = "Package to use for wireguard-ui";
    };

    tools = lib.mkOption {
      type = lib.types.package;
      default =
        if (iface.type or "wireguard") == "amneziawg" then pkgs.amneziawg-tools else pkgs.wireguard-tools;
      defaultText = lib.literalExpression "pkgs.amneziawg-tools for AmneziaWG, pkgs.wireguard-tools otherwise";
      description = "Package providing wg/wg-quick used by the in-place reloader";
    };

    address = lib.mkOption {
      type = lib.types.str;
      default = "0.0.0.0";
      description = "Address on which the web UI listens";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 5000;
      description = "Port on which the web UI listens";
    };

    interface = lib.mkOption {
      type = lib.types.str;
      default = "wg0";
      description = "WireGuard interface the UI manages";
    };

    configDir = lib.mkOption {
      type = lib.types.path;
      default = "/etc/wireguard/";
      description = "Directory for UI configs when wg-quick has no configFile";
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = lib.literalExpression ''{ WGUI_MTU = "1420"; }'';
      description = "Extra WGUI_* environment variables passed to the service";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to open the firewall for the web UI";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    systemd.services.wireguard-ui = {
      description = "WireGuard UI web interface";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      path = [
        cfg.tools
        config.systemd.package
      ];
      environment = {
        # https://github.com/ngoduykhanh/wireguard-ui/pull/660
        WGUI_MTU = "1420";
        #? existing databases keep the path from global settings
        WGUI_CONFIG_FILE_PATH = configFile;
      }
      // cfg.environment;
      serviceConfig = {
        ExecStart = "${lib.getExe cfg.package} --bind-address ${cfg.address}:${toString cfg.port}";
        WorkingDirectory = "/var/lib/wireguard-ui";
        StateDirectory = "wireguard-ui";
        Restart = "always";
      };
    };

    # https://github.com/ngoduykhanh/wireguard-ui#using-systemd
    systemd.paths.wireguard-ui-watcher = {
      enable = watchConfig;
      description = "Watch ${configFile} for changes";
      wantedBy = [ "multi-user.target" ];
      before = [ "wireguard-ui.service" ];
      #? wait for close instead of syncing a partially written peer list
      pathConfig.PathChanged = configFile;
    };
    systemd.services.wireguard-ui-watcher = {
      enable = watchConfig;
      description = "Reload WireGuard interface ${cfg.interface}";
      after = [
        "network.target"
        "wg-quick-${cfg.interface}.service"
      ];
      path = [ cfg.tools ];
      script = ''
        if ! ${reloadTool} show ${lib.escapeShellArg cfg.interface} >/dev/null 2>&1; then
          exit 0
        fi

        #? never pass an empty peer list to syncconf if strip fails
        stripped=$(${reloadTool}-quick strip ${lib.escapeShellArg configFile}) || exit 1
        [ -n "$stripped" ] || exit 1
        ${reloadTool} syncconf ${lib.escapeShellArg cfg.interface} /dev/stdin <<< "$stripped"
      '';
      serviceConfig.Type = "oneshot";
    };

    systemd.tmpfiles.rules = [
      "d ${dirOf configFile} :0700 :root :root -"
    ];

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ cfg.port ];
  };
}
