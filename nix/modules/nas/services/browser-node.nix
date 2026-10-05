#? isolated browser node for AI automation and human interaction via noVNC
{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.nas;
  app = cfg.apps.browser-node;
  inherit (cfg.browser-node) port mcpPort;
  sbMcp = pkgs.flakePackages.seleniumbase-mcp;
in
{
  config = {
    nas.apps.browser-node = {
      zone = "untrusted";
      #? keep direct MCP access over SSH, not the noVNC dashboard
      allowUsers.${cfg.user} = [ mcpPort ];
      #? the registry opens both ports in the guest firewall
      #? noVNC, behind authelia
      route = {
        subdomain = "ai-browser";
        portal = {
          section = "dev";
          order = 40;
          name = "AI Browser";
          icon = "google-chrome";
        };
        inherit port;
      };
      hardening.gpu = true;
    };

    nas.apps.browser-node.nspawn = {
      bindMounts."/etc/nix".hostPath = "/etc/nix";

      config =
        { pkgs, ... }:
        let
          home = "/var/lib/browser-node";
          display = {
            DISPLAY = ":99";
            HOME = home;
          };
          mkService = lib.recursiveUpdate {
            wantedBy = [ "multi-user.target" ];
            serviceConfig = {
              User = app.user;
              Group = app.group;
              Restart = "always";
              RestartSec = "2s";
            };
          };

          novncWeb = pkgs.runCommand "novnc-web" { } ''
            mkdir --parents $out
            cp --recursive ${pkgs.novnc}/share/webapps/novnc/* $out/
            ln --symbolic --force vnc.html $out/index.html
          '';

          chromeWrapped = pkgs.writeShellScriptBin "chrome-accelerated" ''
            exec ${lib.getExe pkgs.google-chrome} \
              --enable-gpu \
              --ignore-gpu-blocklist \
              --use-gl=angle \
              --use-angle=vulkan \
              --enable-features=VaapiVideoDecoder \
              --disable-dev-shm-usage \
              --no-first-run \
              --no-default-browser-check \
              --start-maximized \
              "$@"
          '';
        in
        {
          nixpkgs.config.allowUnfree = true;

          users.users.${app.user} = {
            isNormalUser = true;
            inherit home;
          };

          systemd.tmpfiles.rules = [
            "d ${home} 0750 ${app.user} ${app.group} -"
            "d ${home}/chrome-profile 0750 ${app.user} ${app.group} -"
          ];

          systemd.services.xvfb = mkService {
            description = "X Virtual Framebuffer Display Server";
            serviceConfig.ExecStart = "${pkgs.xorg-server}/bin/Xvfb ${display.DISPLAY} -screen 0 1920x1080x24 -ac +extension GLX +render -noreset";
          };

          systemd.services.openbox = mkService {
            description = "Openbox Window Manager for Xvfb";
            after = [ "xvfb.service" ];
            requires = [ "xvfb.service" ];
            environment = display;
            serviceConfig.ExecStart = "${pkgs.openbox}/bin/openbox";
          };

          systemd.services.x11vnc = mkService {
            description = "x11vnc VNC Server for Xvfb";
            after = [ "xvfb.service" ];
            requires = [ "xvfb.service" ];
            serviceConfig.ExecStart = "${lib.getExe pkgs.x11vnc} -display ${display.DISPLAY} -forever -shared -nopw -listen 127.0.0.1 -rfbport 5900";
          };

          systemd.services.novnc = mkService {
            description = "noVNC Web Interface via Websockify";
            after = [ "x11vnc.service" ];
            requires = [ "x11vnc.service" ];
            serviceConfig.ExecStart = "${lib.getExe pkgs.python3Packages.websockify} --web ${novncWeb} ${toString port} 127.0.0.1:5900";
          };

          systemd.services.seleniumbase-mcp = mkService {
            description = "SeleniumBase Pure CDP Mode MCP Server";
            after = [
              "xvfb.service"
              "openbox.service"
            ];
            requires = [ "xvfb.service" ];
            environment = display // {
              CHROME_USER_DATA_DIR = "${home}/chrome-profile";
              CHROME_BIN = "${chromeWrapped}/bin/chrome-accelerated";
              SELENIUMBASE_HEADLESS = "false";
              MCP_TRANSPORT = "sse";
              MCP_HOST = "0.0.0.0";
              MCP_PORT = toString mcpPort;
            };
            serviceConfig = {
              WorkingDirectory = home;
              ExecStart = lib.getExe sbMcp;
              RestartSec = "3s";
            };
          };
        };
    };
  };
}
