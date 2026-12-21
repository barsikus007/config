{
  lib,
  pkgs,
  config,
  inputs,
  nixcordContext,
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

  themed = config.stylix.enable or false;
  choices = nixcordContext.files.sunbirdSettings;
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
  imports = [ inputs.nixcord.homeModules.default ];

  programs.nixcord = {
    enable = true;
    discord.phoenix = {
      enable = true;
      clientMod = "sunbird";
      sunbird.themes = lib.optionalAttrs (themed && !switchesTheme) { stylix = theme; };
    };
    config.plugins = {
      #? https://4evy.github.io/nixcord/?category=sunbird#sec-options
      sunbird = {
        #? vencord analogs
        fakenitro.enable = true;
        no-f1.enable = true;
        platform-indicators.enable = true;
        reverse-image-search.enable = true;
        silent-typing = {
          enable = true;
          show_button = false;
        };
        copy-user-urls.enable = true;
        #! no Ctrl+Up to reply
        desktop-themes = {
          enable = themed;
        }
        // lib.optionalAttrs themed { theme = "file:stylix.theme.css"; };

        #? debloat
        no-ads.enable = true;
        no-telemetry.enable = true;
        clear-urls.enable = true;

        #? QoLs
        gif-paste.enable = true;
        server-details.enable = true;
        favorite-anything.enable = true;
        bigger-stream-preview.enable = true;
        stream-codec-selector.enable = true;
      };
      #? restrictions
      fakeNitro.enable = true;
      webScreenShareFixes.enable = true;
      showHiddenChannels.enable = true;
      showConnections.enable = true;
      silentTyping.enable = true;
      forceOwnerCrown.enable = true;
      platformIndicators.enable = true;
      permissionFreeWill.enable = true;
      #! breaks loading for now
      # noMosaic.enable = true;
      voiceMessages.enable = true;
      biggerStreamPreview.enable = true;
      greetStickerPicker.enable = true;
      volumeBooster.enable = true;
      betterYouTubeEmbeds.enable = true;

      #? additions
      shikiCodeblocks.enable = true;
      reverseImageSearch.enable = true;
      # messageLogger.enable = true;

      #? tweaks
      noF1.enable = true;
      betterGifAltText.enable = true;
      alwaysTrust.enable = true;
      quickReply.enable = true;
      previewMessage.enable = true;
      pictureInPicture.enable = true;
      copyUserUrls.enable = true;

      #? idk
      alwaysAnimate.enable = true;
      secretRingToneEnabler.enable = true;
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
  home.activation.sunbird-settings = lib.mkForce (
    lib.hm.dag.entryAfter [ "linkGeneration" ] /* bash */ ''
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
    ''
  );
}
