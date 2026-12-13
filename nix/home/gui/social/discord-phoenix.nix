{
  lib,
  pkgs,
  config,
  inputs,
  options,
  osConfig,
  ...
}:
let
  inherit (import ../../../lib { inherit pkgs; }) replaceDesktopItem;
  sunbirdHome = config.programs.nixcord.discord.phoenix.sunbird.configDir;
  sunbirdDir = lib.removePrefix "${config.xdg.dataHome}/" sunbirdHome;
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
  choices = (import "${inputs.nixcord}/modules/lib/config/common.nix" {
    inherit lib pkgs config options;
  }).files.sunbirdSettings;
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
    sunbird = {
      enable = true;
      config.plugins = {
        #! no Ctrl+Up to reply
        fakenitro.enable = vencord.fakeNitro.enable;
        no-f1.enable = vencord.noF1.enable;
        platform-indicators = {
          enable = vencord.platformIndicators.enable;
          memberList = true;
          messageHeaders = true;
          profileBadges = true;
        };
        reverse-image-search.enable = vencord.reverseImageSearch.enable;
        silent-typing = {
          enable = vencord.silentTyping.enable;
          enabled = true;
          show_button = false;
        };
        desktop-themes = { enable = themed; } // lib.optionalAttrs themed { theme = "file:stylix.theme.css"; };
        favorite-anything.enable = true;
        clear-urls.enable = true;
        no-telemetry.enable = true;
        bigger-stream-preview.enable = true;
        no-ads.enable = true;
        gif-paste.enable = true;
      };
      config.themes = lib.optionalAttrs (themed && !switchesTheme) { stylix = theme; };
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

  xdg.dataFile."${sunbirdDir}/stylix.css" = lib.mkIf themed { source = theme; };

  # sunbird rewrites plugins.json
  # merge nixcord's settings instead of replacing fields managed by sunbird
  home.activation.sunbird-settings = lib.mkForce (lib.hm.dag.entryAfter [ "linkGeneration" ] /* bash */ ''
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
    )
    sunbird_merge_settings
  '');
}
