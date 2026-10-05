{
  lib,
  pkgs,
  config,
  ...
}:
#? Lampac media balancer container (via oci-containers) with declarative accsdb, TelegramAuth and TorrServer
#! configs here are SHIT
#! https://alcofuck.net/modules.html
#! https://github.com/lampac-nextgen/lampac/tree/main/Shared/Models/AppConf
#! https://github.com/search?q=repo%3Alampac-nextgen%2Flampac+public+class+ModuleConf&type=code
let
  cfg = config.nas;
  lampacCfg = cfg.lampac;
  tg = lampacCfg.telegram;
  app = cfg.apps.lampac;
  secret = name: config.sops.secrets."nas-apps/lampac/lampac/${name}".path;
  placeholder_ = name: config.sops.placeholder."nas-apps/lampac/lampac/${name}";

  skipIntro = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/emoorpheus/lampa-skip-intro/v1.2.3/dist/autoskip.js";
    hash = "sha256-0Conks5dh9U8haCCZz1ogDGPKU9PgxFmaORSkqjCQns=";
  };

  #? declarative TorrServer configuration
  torrServerSettings = builtins.toJSON {
    EnableIPv6 = true;
    DisableUpload = true; # not today, thanks
    DisableUPNP = true; # peer ports published manually
    PeersListenPort = lampacCfg.peerListenPort;
  };

  ownerPlaceholder = placeholder_ "owner-telegram-id";

  initConfig = {
    #? defaults: https://github.com/lampac-nextgen/lampac/blob/main/config/base.conf
    cub.domain = "cub.red";
    accsdb.enable = true;
    Kodik.cache_time = 1; # refresh stale CDN links after 1 minute instead of 40
    #? excluding TelegramAuth* which is skipped by default
    BaseModule.SkipModules = [
      "Catalog"
      "Tracks"
      "Transcoding"
      "WebLog"
      "CacheMedia"
      "ForkPlayerXML"
      "MsxNative"
      "Potok"
    ];
    LampaWeb.initPlugins = {
      watch_together = true;
    };
    LampaWeb.customPlugins = [
      {
        url = "{localhost}/autoskip.js";
        status = 1;
        name = "Skip Intro";
        author = "emoorpheus";
      }
    ];
    #? Lampa drops stationary mouse clicks on desktop Linux unless it recognizes the browser
    LampaWeb.appReplace.${lib.escapeRegex ''agent.indexOf("windows nt") > -1''} =
      ''$& || (/\(x11; [^)]*\blinux\b/.test(agent) && !tv())'';
    gst.enable = true;
  }
  // lib.optionalAttrs tg.enable {
    TelegramAuth = {
      enable = true;
      auto_provision_users = true;
      max_active_devices_per_user = 5; # 0 by default
      mutations_api_secret = placeholder_ "mutations-secret";
      owner_telegram_ids = [ ownerPlaceholder ];
    };

    TelegramAuthBot = {
      enable = true;
      bot_token = placeholder_ "bot-token";
      mutations_api_secret = placeholder_ "mutations-secret";
      service_display_name = tg.serviceDisplayName;
      owner_telegram_ids = [ ownerPlaceholder ];
    };
  };

  #! upstream has no way to split secrets out of init.conf
  #! init.yaml is silently ignored by the image (verified: values never reach current.conf), json only
  initConfPath = config.sops.templates."lampac-init.conf".path;
in
{
  config = lib.mkMerge [
    {
      nas.apps.lampac = {
        containerUid = 1000;
        route = {
          port = 9118;
          passHostHeader = true;
          portal = {
            section = "media";
            order = 40;
            icon = "movie";
          };
          authelia = false;
        };
        ports = {
          tcp = [ lampacCfg.peerListenPort ];
          udp = [ lampacCfg.peerListenPort ];
        };
        secrets = [
          "lampac/passwd"
        ]
        ++ lib.optionals tg.enable [
          "lampac/bot-token"
          "lampac/bot-username"
          "lampac/mutations-secret"
          "lampac/owner-telegram-id"
        ];
        hardening.gpu = true;

        patches = [
          ./patches/lampac-watchtogether-dash.patch
        ]
        ++ lib.optional tg.enable ./patches/lampac-telegram-token.patch;
        postPatch = ''
          #? Lampac copies the template over settings.json only when TorrServer-linux is missing
          template=/lampac/module/TorrServer/settings.json
          settings=/lampac/data/ts/settings.json
          input=$settings
          if [ ! -f "$input" ]; then input=$template; fi
          if [ ! -f /lampac/data/ts/TorrServer-linux ]; then settings=$template; fi
          tmp=$(mktemp "$settings.XXXXXXXX")
          trap 'rm --force "$tmp"' EXIT
          jq --exit-status --argjson overrides '${torrServerSettings}' '
            if (.BitTorr | type) != "object" then error("missing BitTorr settings") end
            | .BitTorr += $overrides
          ' "$input" > "$tmp"
          mv --no-target-directory "$tmp" "$settings"

          #? enable required dynamic modules directly in container filesystem
          for m in WatchTogether AdminPanel ${lib.optionalString tg.enable "Community/TelegramAuth Community/TelegramAuthBot"}; do
            manifest="/lampac/module/$m/manifest.json"
            if [ ! -f "$manifest" ]; then continue; fi
            tmp=$(mktemp "$manifest.XXXXXXXX")
            jq --exit-status '.enable = true' "$manifest" > "$tmp"
            mv --no-target-directory "$tmp" "$manifest"
          done
        ''
        + lib.optionalString tg.enable ''
          #? generate deny.js with configured telegram bot username, service name and token patch
          plugins=/lampac/module/LampaWeb/plugins
          tmp=$(mktemp "$plugins/deny.js.XXXXXXXX")
          jq --raw-input --slurp --join-output --exit-status \
            --rawfile username /run/secrets/bot-username --arg quote "'" \
            --arg service ${lib.escapeShellArg tg.serviceDisplayName} '
            def replace($key; $value):
              split($quote + $key + $quote)
              | if length != 2 then error("unexpected Telegram template: " + $key) else join($value | tojson) end;
            ($username | rtrimstr("\n") | rtrimstr("\r")) as $bot
            | replace("{botUsername}"; if $bot == "" then error("the secret bot-username is empty") else $bot end)
            | replace("{serviceName}"; $service)
          ' "$plugins/telegram_auth_gate.js" > "$tmp"
          mv --no-target-directory "$tmp" "$plugins/deny.js"
        '';

        container = {
          inherit (lampacCfg) image;
          cmd = [
            "/usr/share/dotnet/dotnet"
            "Core.dll"
          ];

          extraOptions = [ "--shm-size=1024m" ];

          volumes = [
            "${initConfPath}:/lampac/init.conf:ro"
            "${skipIntro}:/lampac/wwwroot/autoskip.js:ro"
            "${lib.getExe pkgs.pkgsStatic.jq}:/usr/local/bin/jq:ro"
            "${secret "passwd"}:/lampac/passwd:ro"
            #! accsdb users live here, not in the repo: the file holds their passwords
            "${app.dataDir}/users.json:/lampac/users.json"
            "${app.dataDir}/cache/:/lampac/cache/"
            "${app.dataDir}/database/:/lampac/database/"
            "${app.dataDir}/ts/:/lampac/data/ts/"
          ]
          ++ lib.optional tg.enable "${secret "bot-username"}:/run/secrets/bot-username:ro";
        };
      };
    }

    (lib.mkIf app.enable {
      #? a file mount: the registry creates the directories of the volumes itself
      systemd.tmpfiles.rules = [
        "f ${app.dataDir}/users.json 0640 ${app.user} ${app.group} -"
      ];

      #? template generated via sops so secrets/placeholders are resolved
      sops.templates."lampac-init.conf" = {
        content =
          if tg.enable then
            builtins.replaceStrings [ ''"${ownerPlaceholder}"'' ] [ ownerPlaceholder ] (
              builtins.toJSON initConfig
            )
          else
            builtins.toJSON initConfig;
        #? the container root is the app account
        inherit (app) uid;
      };
    })
  ];
}
