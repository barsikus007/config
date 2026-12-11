{
  lib,
  pkgs,
  config,
  options,
  osConfig,
  ...
}:
let
  inherit (import ../../../lib { inherit pkgs; }) replaceDesktopItem;
  sunbirdDir = "discord-phoenix/sunbird-nix";
  sunbirdHome = "${config.xdg.dataHome}/${sunbirdDir}";
  phoenix = config.programs.nixcord.finalPackage.phoenix;
  desktopFile = "com.discord.libdiscord.desktop";
  openDiscordLink = pkgs.writeShellScript "discord-phoenix-open-link" ''
    url=$1
    exec ${lib.getExe phoenix} "discord://''${url#https://}"
  '';

  vencord = config.programs.nixcord.config.plugins;
  themed = config.stylix.enable or false;
  #? https://github.com/sunbird-tools/plugins
  #? https://github.com/sunbird-tools/sunbird/tree/main/plugins
  plugins = {
    #! Ctrl+Up to reply
    fakenitro = vencord.fakeNitro.enable;
    no-f1 = vencord.noF1.enable;
    platform-indicators = vencord.platformIndicators.enable;
    reverse-image-search = vencord.reverseImageSearch.enable;
    silent-typing = vencord.silentTyping.enable;
    desktop-themes = themed;
    favorite-anything = true;
    clear-urls = true;
    no-telemetry = true;
    bigger-stream-preview = true;
    no-ads = true;
    gif-paste = true;
  };
  enabled = lib.attrNames (lib.filterAttrs (_: lib.id) plugins);
  disabled = lib.attrNames (lib.filterAttrs (_: on: !on) plugins);
  site = pkgs.fetchurl {
    url = "https://github.com/sunbird-tools/sunbird/releases/download/v${config.programs.nixcord.discord.phoenix.sunbird.package.version}/site.tar.gz";
    hash = "sha256-hMXleDyEt+MxCTBxgA4hxZxthSksbRlMliIX9bECMQI=";
  };
  pluginBundles = pkgs.runCommand "sunbird-plugins" { } ''
    mkdir "$out"
    tar --extract --gzip --file ${site} --directory "$out" ${
      lib.escapeShellArgs (map (name: "plugins/${name}.wasm") enabled)
    }
  '';
  choices = pkgs.writeText "sunbird-settings.json" (
    builtins.toJSON {
      inherit enabled disabled;
      settings = {
        platform-indicators = {
          memberList = true;
          messageHeaders = true;
          profileBadges = true;
        };
        silent-typing = {
          enabled = true;
          show_button = false;
        };
      }
      // lib.optionalAttrs themed {
        desktop-themes.theme = "file:stylix.theme.css";
      };
    }
  );
  colors = config.lib.stylix.colors.withHashtag;
  switchesTheme = osConfig.stylix-activationless.enable or false;
  theme = pkgs.writeText "stylix.theme.css" /* css */ ''
    ${lib.optionalString (lib.elem config.stylix.polarity [
      "light"
      "dark"
    ]) "/* @mode ${config.stylix.polarity} */"}
    :root {
      --bg-tertiary: ${colors.base00};
      --bg-secondary: ${colors.base01};
      --bg-primary: ${colors.base00};
      --bg-elevated: ${colors.base02};
      --accent-color: ${colors.base0D};
      --text-normal: ${colors.base05};
      --text-muted: ${colors.base04};
      --ui-border-color: ${colors.base02};
    }
  '';
in
{
  programs.nixcord.discord.phoenix = {
    enable = true;
    package = options.programs.nixcord.discord.phoenix.package.default.override {
      useFHSEnv = true;
      buildFHSEnv =
        attrs:
        pkgs.buildFHSEnv (
          final:
          (attrs final)
          // {
            profile = "export PHOENIX_HOME=${lib.escapeShellArg sunbirdHome}";
          }
        );
    };
    sunbird = {
      enable = true;
      pluginsDir = "${sunbirdHome}/plugins";
    };
  };

  xdg.autostart.entries = [
    (replaceDesktopItem phoenix desktopFile "${lib.getExe phoenix} --start-minimized")
  ];

  xdg.mimeApps.defaultApplications."x-scheme-handler/discord" = desktopFile;
  xdg.configFile."handlr/handlr.toml".text = /* toml */ ''
    [[handlers]]
    exec = "${openDiscordLink} %u"
    regexes = ['^https://(www\.)?discord\.com/.*']
  '';

  xdg.dataFile =
    lib.genAttrs' enabled (
      name:
      lib.nameValuePair "${sunbirdDir}/plugins/${name}.wasm" {
        source = "${pluginBundles}/plugins/${name}.wasm";
      }
    )
    // lib.optionalAttrs themed {
      "${sunbirdDir}/stylix.css".source = theme;
    };

  # sunbird rewrites plugins.json
  home.activation.sunbirdSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] /* bash */ ''
    sunbird_merge_settings() (
      home=${lib.escapeShellArg sunbirdHome}
      export PATH=${
        lib.makeBinPath [
          pkgs.coreutils
          pkgs.jq
        ]
      }
      run mkdir --parents "$home"
      if [ -f "$home/plugins.json" ]; then
        current="$home/plugins.json"
      else
        current=${pkgs.writeText "sunbird-empty.json" "{}"}
      fi

      merged=$(jq --slurp '
        .[0] as $current | .[1] as $managed |
        $current * {
          enabled: (($current.enabled // []) - $managed.disabled + $managed.enabled | unique),
          disabled: (($current.disabled // []) - $managed.enabled + $managed.disabled | unique),
          settings: (($current.settings // {}) * $managed.settings)
        }
      ' "$current" ${choices})

      if [ -z "''${DRY_RUN:-}" ]; then
        tmp=$(mktemp "$home/.plugins.XXXXXXXX")
        trap 'rm --force "$tmp"' EXIT
        printf '%s\n' "$merged" > "$tmp"
        mv --force --no-target-directory "$tmp" "$home/plugins.json"
      fi
      ${lib.optionalString (themed && !switchesTheme) ''
        run mkdir --parents "$home/themes"
        run install --compare --mode=644 ${theme} "$home/themes/stylix.theme.css"
      ''}
    )
    sunbird_merge_settings
  '';
}
