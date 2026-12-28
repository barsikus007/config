{
  lib,
  config,
  inputs,
  ...
}:
let
  cfg = config.nas;
  app = cfg.apps.hermes;
  browserEnabled = cfg.apps.browser-node.enable or false;
  userHome = config.users.users.${cfg.user}.home;
in
{
  config = {
    nas.apps.hermes = {
      zone = "untrusted";
      allow = [
        "omniroute:20128"
      ]
      ++ lib.optional browserEnabled "browser-node:${toString cfg.browser-node.mcpPort}";
      hardening.gpu = true;
    };

    #? the home is ephemeral and the bind source of the container must exist
    systemd.tmpfiles.rules = lib.mkIf app.enable [
      "d ${userHome}/config 0755 ${cfg.user} ${cfg.group} -"
    ];

    nas.apps.hermes.nspawn = {
      bindMounts = {
        "/var/lib/hermes/config".hostPath = "${userHome}/config";
        "${userHome}/config".hostPath = "${userHome}/config";
        "/etc/nix".hostPath = "/etc/nix";
      };

      config =
        { lib, pkgs, ... }:
        {
          imports = [
            inputs.hermes-agent.nixosModules.default
          ];

          services.hermes-agent = {
            enable = true;
            inherit (app) user group;
            package = inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.minimal.override {
              extraDependencyGroups = [
                "messaging"
                "edge-tts"
                "parallel-web"
                "voice"
                #! платно
                # "fal"
                # "exa"
                # "firecrawl"
                # "tts-premium"
                #! тоже платно или с условием
                # "anthropic"
                # "azure-identity"
                # "bedrock"
                # "daytona"
                # "dingtalk"
                # "feishu"
                # "modal"
                # "vercel"
              ];
            };
            addToSystemPackages = true;
            hermesHomeFiles."SOUL.md" = lib.concatStringsSep "\n\n" [
              (builtins.readFile "${inputs.hermes-agent}/SOUL.md")
              (builtins.readFile ../../../.config/claude/SOUL.md)
            ];
            settings = {
              auth.adopt_external_logins = false;
              updates.check = false;
              prompt_caching.cache_ttl = "auto";
              agent.environment_hint = ''
                you run as ${app.user} inside the NixOS systemd-nspawn container "hermes" on the NAS
                your local terminal and file tools operate inside this container, not on the NAS host
                use nix shell or nix run with flake references such as nixpkgs#<package> for extra tools, not apt, dnf or pacman
                Nix uses the host daemon through a shared socket; /nix/store is read-only here, never modify it manually
                use mcp-nixos for Nix package and option lookups
                keep persistent work in /var/lib/hermes/workspace/ and agent state in /var/lib/hermes/.hermes/
                the mounted config/ checkout is shared with the host, not a disposable copy
                system and container configuration is managed outside this container; do not run system builds or switch commands
              ''
              + lib.optionalString browserEnabled ''
                browser-node is a separate NixOS container at ${cfg.apps.browser-node.address}
                use the configured browser MCP at http://browser-node:${toString cfg.browser-node.mcpPort}/sse for SeleniumBase CDP automation
                its current IP endpoint is http://${cfg.apps.browser-node.address}:${toString cfg.browser-node.mcpPort}/sse; prefer the hostname over hardcoded IPs
                the human can use the same headed Chrome through noVNC at ${cfg.edge.routes.browser-node.url}/vnc.html
                Chrome uses AMD GPU acceleration and keeps cookies and sessions in /var/lib/browser-node/chrome-profile/ on browser-node
                only the browser MCP port is allowed directly from this container, not the noVNC port
              '';
              # plugins.entries.hermes-telegram-enhanced.allow_gateway_injection = true;
              # platform_toolsets.telegram = [
              #   "hermes-telegram"
              #   "telegram_enhanced"
              # ];
            };
            mcpServers =
              lib.mapAttrs (_name: server: {
                inherit (server)
                  command
                  args
                  env
                  url
                  headers
                  ;
                enabled = server.enabled != false;
              }) config.home-manager.users.${cfg.user}.programs.mcp.servers
              // {
                browser = lib.mkIf browserEnabled {
                  url = "http://browser-node:${toString cfg.browser-node.mcpPort}/sse";
                };
              };
            # mcpServers = lib.mapAttrs (_name: srv: {
            #   command = srv.command or null;
            #   args = srv.args or [ ];
            #   env = srv.env or { };
            #   url = srv.url or null;
            #   headers = srv.headers or { };
            # }) (config.home-manager.users.${username}.programs.mcp.servers or { });
            extraPlugins = [
              (
                let
                  src = pkgs.fetchFromGitHub {
                    owner = "roziscoding";
                    repo = "hermes-telegram-guest-mode";
                    tag = "v1.2.1";
                    hash = "sha256-1fs1Sc1Rexo62oQ4HpEHzsHuM/cg/tBb8ZxjxXu5U34=";
                    name = "telegram-guest";
                  };
                in
                pkgs.runCommand "telegram-guest" { } ''
                  cp --recursive ${src} $out
                  chmod --recursive +w $out
                  ${pkgs.python3}/bin/python3 - "$out/adapter.py" <<'EOF'
                  import sys

                  target = sys.argv[1]
                  with open(target, "r") as f:
                      code = f.read()

                  # 1. standalone sender compatibility with newer core
                  code = code.replace(
                      'standalone_sender_fn=telegram_base._standalone_send,',
                      'standalone_sender_fn=getattr(telegram_base, "_standalone_send", None) or getattr(__import__("plugins.platforms.telegram.standalone", fromlist=["standalone_send"]), "standalone_send", None),',
                  )

                  # 2. forward **kwargs in stream consumer patch (accepts redacted=...)
                  code = code.replace(
                      'is_turn_final: bool = True,\n    ) -> bool:',
                      'is_turn_final: bool = True,\n        **kwargs,\n    ) -> bool:',
                  )
                  code = code.replace(
                      'is_turn_final=is_turn_final,\n            )',
                      'is_turn_final=is_turn_final,\n                **kwargs,\n            )',
                  )
                  code = code.replace(
                      'finalize: bool = False,\n    ):',
                      'finalize: bool = False,\n        **kwargs,\n    ):',
                  )
                  code = code.replace(
                      'finalize=finalize,\n            )',
                      'finalize=finalize,\n                **kwargs,\n            )',
                  )

                  # 3. env overrides & credentials come from gateway_env since 1.2.1
                  compile(code, target, "exec")

                  with open(target, "w") as f:
                      f.write(code)
                  EOF
                ''
              )
            ];
          };

          #? the links in the bound /etc/nix resolve to the files of the guest, so the host settings do not reach it
          nix.settings.experimental-features = [
            "nix-command"
            "flakes"
          ];

          systemd.services.hermes-agent = {
            path = [ config.nix.package ];
            preStart = lib.mkBefore ''
              systemd-tmpfiles --create --prefix=/var/lib/hermes
              rm --force /var/lib/hermes/.hermes/.managed
            '';
            environment.HERMES_MANAGED = lib.mkForce "false";
          };
        };
    };
  };
}
