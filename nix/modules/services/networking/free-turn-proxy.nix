{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.services.free-turn-proxy;
  clientStateDir = "/var/lib/free-turn-proxy-client";
  vkSessionFile = "${clientStateDir}/free-turn-proxy/vk_session.json";

  obfProfiles = [
    "none"
    "rtpopus"
    "rtpopus2"
    "rtpopus3"
  ];

  #? -obf-key has no env fallback upstream, so read the secret at start time
  mkExec =
    {
      binary,
      flags,
      obfKeyFile,
    }:
    let
      args = lib.escapeShellArgs flags;
    in
    if obfKeyFile == null then
      "${cfg.package}/bin/${binary} ${args}"
    else
      pkgs.writeShellScript "${binary}-start" ''
        exec ${cfg.package}/bin/${binary} ${args} -obf-key "$(cat "$CREDENTIALS_DIRECTORY/obf-key")"
      '';

  commonFlags =
    c:
    [
      "-mode"
      c.mode
      "-obf-profile"
      c.obfProfile
    ]
    ++ lib.optionals (c.obfTiming != null) [
      "-obf-timing"
      c.obfTiming
    ]
    ++ lib.optional c.debug "-debug"
    ++ c.extraFlags;

  mkService =
    {
      binary,
      c,
      description,
      flags,
      hardening,
      name,
      credentials ? [ ],
      environment ? { },
      preStart ? "",
    }:
    lib.mkIf c.enable {
      inherit description environment preStart;
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      serviceConfig = {
        ExecStart = mkExec {
          inherit binary flags;
          inherit (c) obfKeyFile;
        };
        LoadCredential = lib.optional (c.obfKeyFile != null) "obf-key:${c.obfKeyFile}" ++ credentials;
        Restart = "always";
        RestartSec = 5;
        StateDirectory = name;
        WorkingDirectory = "/var/lib/${name}";
      }
      // hardening;
    };

  hardeningCommon = {
    AmbientCapabilities = [ "" ];
    CapabilityBoundingSet = [ "" ];
    #? implies NoNewPrivileges, RestrictSUIDSGID, and ProtectSystem=strict
    DynamicUser = true;
    LockPersonality = true;
    MemoryDenyWriteExecute = true;
    PrivateDevices = true;
    PrivateTmp = true;
    ProtectClock = true;
    ProtectControlGroups = true;
    ProtectHome = true;
    ProtectHostname = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectProc = "invisible";
    RestrictAddressFamilies = [
      "AF_INET"
      "AF_INET6"
      "AF_UNIX"
    ];
    RestrictNamespaces = true;
    RestrictRealtime = true;
    SystemCallArchitectures = "native";
    SystemCallErrorNumber = "EPERM";
    SystemCallFilter = [
      "@system-service"
      "~@privileged"
      "~@resources"
    ];
    UMask = "0077";
  };

  sharedOptions = {
    enable = lib.mkEnableOption "";

    mode = lib.mkOption {
      type = lib.types.enum [
        "udp"
        "tcp"
      ];
      default = "udp";
      description = "Tunnel mode: udp for WireGuard, tcp for Xray/sing-box";
    };

    obfProfile = lib.mkOption {
      type = lib.types.enum obfProfiles;
      default = "rtpopus";
      description = "Payload obfuscation wire profile, must match the other side";
    };

    obfKeyFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/run/secrets/free-turn-proxy/obf-key";
      description = ''
        File with the 64 hex char shared key, required when obfProfile is not none
        Generate with `free-turn-proxy-server -gen-obf-key`
      '';
    };

    obfTiming = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "20ms";
      description = "Inter-packet delay, requires a non-none obfuscation profile";
    };

    debug = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Enable debug logs";
    };

    extraFlags = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "-platform"
        "mobile"
      ];
      description = "Extra flags appended to the command line";
    };
  };
in
{
  imports = [
    (lib.mkRemovedOptionModule [
      "services"
      "free-turn-proxy"
      "client"
      "manualCaptcha"
    ] "Free TURN Proxy 5 uses a VK web session. Use vkCookiesFile to load it from a secret file.")
  ];

  options.services.free-turn-proxy = {
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.flakePackages.free-turn-proxy;
      defaultText = lib.literalExpression "pkgs.flakePackages.free-turn-proxy";
      description = "Package providing the client and server binaries";
    };

    server = sharedOptions // {
      enable = lib.mkEnableOption "free-turn-proxy server (VPS side)";

      listen = lib.mkOption {
        type = lib.types.str;
        default = "0.0.0.0:56000";
        description = "Public listen address ip:port, always UDP on the wire";
      };

      connect = lib.mkOption {
        type = lib.types.str;
        example = "127.0.0.1:51820";
        description = "Local backend host:port, WireGuard or Xray";
      };

      clientsFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        example = "/var/lib/free-turn-proxy/clients.json";
        description = "JSON allowlist path, enables Client ID authorization when set";
      };

      openFirewall = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether to open the UDP listen port";
      };
    };

    client = sharedOptions // {
      enable = lib.mkEnableOption "free-turn-proxy client";

      listen = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1:9000";
        description = "Local address the WireGuard or Xray client connects to";
      };

      peer = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "1.2.3.4:56000";
        description = "Server address on the VPS, host:port";
      };

      dnsMode = lib.mkOption {
        type = lib.types.enum [
          "auto"
          "plain"
          "doh"
        ];
        default = "auto";
        description = "Resolver mode: auto, plain, or doh";
      };

      dnsServers = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "1.1.1.1:53" ];
        description = "Custom DNS servers";
      };

      subUrl = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "https://example.com/sub.md";
        description = ''
          Subscription URL for server list
          Format: https://github.com/hackdiaz-dev/free-turn-proxy/blob/v5.1.0/docs/sub.md
        '';
      };

      links = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "https://vk.ru/call/join/AAA" ];
        description = "VK Calls or VK WorkSpace guest (https://calls.myteam.mail.ru/join/...) links used as TURN creds source, required unless provider is direct; WorkSpace links switch provider vk to workspace";
      };

      provider = lib.mkOption {
        type = lib.types.enum [
          "vk"
          "workspace"
          "direct"
        ];
        default = "vk";
        description = "TURN creds source: vk (VK Calls relay, needs a VK session), workspace (VK WorkSpace guest relay, no account) or direct (peer direct)";
      };

      streams = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = null;
        description = "Number of parallel TURN streams (-n), null for provider default (vk, workspace: 12; direct: 1)";
      };

      streamsPerCred = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = null;
        description = "TURN streams per cached VK credentials (only provider vk)";
      };

      platform = lib.mkOption {
        type = lib.types.nullOr (
          lib.types.enum [
            "desktop"
            "mobile"
          ]
        );
        default = null;
        description = "VK auth persona device class: desktop or mobile (only provider vk)";
      };

      vkCookiesFile = lib.mkOption {
        type = lib.types.nullOr lib.types.externalPath;
        default = null;
        example = "/run/secrets/free-turn-proxy/vk-session";
        description = ''
          File with a VK Cookie header value or vk_session.json, only used by the VK provider.
          The service copies it into its state directory when the input changes so the client can save refreshed cookies.
          If null, the client uses a saved session.
        '';
      };

      routes = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Automatic host route management to TURN servers (requires CAP_NET_ADMIN)";
      };

      bond = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Bond sessions for single TCP connection (only mode tcp)";
      };

      transport = lib.mkOption {
        type = lib.types.enum [
          "tcp"
          "udp"
        ];
        default = "tcp";
        description = "Transport to the TURN relay";
      };

      clientId = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Client ID checked against the server allowlist, autogenerated when null";
      };
    };
  };

  config = lib.mkIf (cfg.server.enable || cfg.client.enable) {
    assertions = [
      {
        assertion =
          !cfg.server.enable || (cfg.server.obfProfile == "none") == (cfg.server.obfKeyFile == null);
        message = "services.free-turn-proxy.server: obfKeyFile is required with obfProfile != none and unused with none";
      }
      {
        assertion =
          !cfg.client.enable || (cfg.client.obfProfile == "none") == (cfg.client.obfKeyFile == null);
        message = "services.free-turn-proxy.client: obfKeyFile is required with obfProfile != none and unused with none";
      }
      {
        assertion = !cfg.client.enable || cfg.client.peer != null || cfg.client.subUrl != null;
        message = "services.free-turn-proxy.client: peer is required when subUrl is null";
      }
      {
        assertion =
          !cfg.client.enable
          || cfg.client.subUrl != null
          || cfg.client.provider == "direct"
          || cfg.client.links != [ ];
        message = "services.free-turn-proxy.client: links is required unless provider is direct";
      }
      {
        assertion = !cfg.client.enable || !cfg.client.bond || cfg.client.mode == "tcp";
        message = "services.free-turn-proxy.client: bond requires mode tcp";
      }
    ];

    environment.systemPackages = [ cfg.package ];

    systemd.services.free-turn-proxy-server =
      let
        listenPort = lib.toInt (lib.last (lib.splitString ":" cfg.server.listen));
        isLowPort = listenPort < 1024;
      in
      mkService {
        name = "free-turn-proxy-server";
        description = "Free TURN Proxy server";
        c = cfg.server;
        binary = "free-turn-proxy-server";
        flags = [
          "-listen"
          cfg.server.listen
          "-connect"
          cfg.server.connect
        ]
        ++ lib.optionals (cfg.server.clientsFile != null) [
          "-clients-file"
          (toString cfg.server.clientsFile)
        ]
        ++ commonFlags cfg.server;
        hardening =
          hardeningCommon
          // lib.optionalAttrs isLowPort {
            AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
            CapabilityBoundingSet = [ "CAP_NET_BIND_SERVICE" ];
          };
        environment = lib.optionalAttrs (cfg.server.clientsFile != null) {
          CLIENTS_FILE = toString cfg.server.clientsFile;
        };
      };

    systemd.services.free-turn-proxy-client = mkService {
      name = "free-turn-proxy-client";
      description = "Free TURN Proxy client";
      c = cfg.client;
      binary = "free-turn-proxy-client";
      credentials = lib.optional (
        cfg.client.vkCookiesFile != null
      ) "vk-session:${cfg.client.vkCookiesFile}";
      preStart = lib.optionalString (cfg.client.vkCookiesFile != null) ''
        source="$CREDENTIALS_DIRECTORY/vk-session"
        session=${lib.escapeShellArg vkSessionFile}
        checksum="$session.source-sha256"
        digest=$(sha256sum < "$source")
        #? do not overwrite refreshed cookies on restart unless the input changed
        if [ ! -f "$session" ] || [ ! -f "$checksum" ] || [ "$(cat "$checksum")" != "$digest" ]; then
          install --directory --mode=0700 "$(dirname "$session")"
          install --mode=0600 "$source" "$session"
          printf '%s\n' "$digest" > "$checksum"
        fi
      '';
      flags = [
        "-listen"
        cfg.client.listen
        "-provider"
        cfg.client.provider
        "-transport"
        cfg.client.transport
      ]
      ++ lib.optionals (cfg.client.streams != null) [
        "-n"
        (toString cfg.client.streams)
      ]
      ++ lib.optionals (cfg.client.streamsPerCred != null) [
        "-streams-per-cred"
        (toString cfg.client.streamsPerCred)
      ]
      ++ lib.optionals (cfg.client.platform != null) [
        "-platform"
        cfg.client.platform
      ]
      ++ lib.optionals (cfg.client.vkCookiesFile != null) [
        "--vk-cookies-file"
        vkSessionFile
      ]
      ++ lib.optional cfg.client.routes "-routes"
      ++ lib.optional cfg.client.bond "-bond"
      ++ lib.optionals (cfg.client.peer != null) [
        "-peer"
        cfg.client.peer
      ]
      ++ lib.optionals (cfg.client.links != [ ]) [
        "-links"
        (lib.concatStringsSep "," cfg.client.links)
      ]
      ++ lib.optionals (cfg.client.clientId != null) [
        "-client-id"
        cfg.client.clientId
      ]
      ++ lib.optionals (cfg.client.dnsMode != "auto") [
        "-dns-mode"
        cfg.client.dnsMode
      ]
      ++ lib.optionals (cfg.client.dnsServers != [ ]) [
        "-dns-servers"
        (lib.concatStringsSep "," cfg.client.dnsServers)
      ]
      ++ lib.optionals (cfg.client.subUrl != null) [
        "-sub"
        cfg.client.subUrl
      ]
      ++ commonFlags cfg.client;
      hardening =
        hardeningCommon
        // lib.optionalAttrs cfg.client.routes {
          AmbientCapabilities = [ "CAP_NET_ADMIN" ];
          CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
            "AF_NETLINK"
          ];
        };
      #? upstream falls back to XDG_CONFIG_HOME when the binary directory is read-only
      environment.XDG_CONFIG_HOME = clientStateDir;
    };

    networking.firewall.allowedUDPPorts = lib.mkIf (cfg.server.enable && cfg.server.openFirewall) [
      (lib.toInt (lib.last (lib.splitString ":" cfg.server.listen)))
    ];
  };
}
