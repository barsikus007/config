{
  lib,
  pkgs,
  config,
  inputs,
  osConfig,
  ...
}:
let
  inherit (inputs) sunbird;
  inherit (pkgs.stdenv.hostPlatform) system;
  inherit (import ../../../lib { inherit pkgs; }) replaceDesktopItem;
  sunbirdDir = "discord-phoenix/sunbird-nix";
  sunbirdHome = "${config.xdg.dataHome}/${sunbirdDir}";
  sunbirdLoader = pkgs.callPackage ../../../packages/sunbird.nix { inherit sunbird; };
  phoenix = pkgs.flakePackages.discord-phoenix.override { inherit sunbirdLoader sunbirdHome; };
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
  externalPins = "${sunbird}/web/external.json";
  releases = lib.optionals (builtins.pathExists externalPins) (lib.importJSON externalPins);
  readRelease =
    {
      repo,
      sha256,
      tag,
    }:
    let
      baseUrl = "https://github.com/${repo}/releases/download/${tag}/";
      manifest = builtins.fetchurl {
        url = "${baseUrl}external.json";
        inherit sha256;
      };
    in
    lib.filter (plugin: lib.hasPrefix baseUrl plugin.url && lib.hasSuffix ".wasm" plugin.url) (
      lib.importJSON manifest
    );
  releasedPlugins = lib.listToAttrs (
    map (
      plugin:
      lib.nameValuePair plugin.name (
        pkgs.fetchurl {
          inherit (plugin) url sha256;
        }
      )
    ) (lib.concatMap readRelease releases)
  );
  # plugin-pack only accepts crates present in the pinned workspace
  localPlugins = lib.filterAttrs (
    name: _: !(releasedPlugins ? ${name}) && builtins.pathExists "${sunbird}/plugins/${name}/Cargo.toml"
  ) plugins;
  availablePlugins = localPlugins // builtins.intersectAttrs releasedPlugins plugins;
  enabled = lib.attrNames (lib.filterAttrs (_: lib.id) availablePlugins);
  disabled = lib.attrNames (lib.filterAttrs (_: enabled: !enabled) availablePlugins);
  enabledLocal = lib.attrNames (lib.filterAttrs (_: lib.id) localPlugins);
  # sunbird follows our nixpkgs, so its upstream vendoring hash does not apply
  #? importCargoLock needs no hash to bump with every fenix update, at the cost of IFD on rust-src
  rustSrc = sunbird.inputs.fenix.packages.${system}.latest.rust-src;
  pluginBundles = sunbird.packages.${system}.plugins.overrideAttrs (_: {
    cargoDeps = pkgs.symlinkJoin {
      name = "cargo-vendor-dir";
      paths = [
        (pkgs.rustPlatform.importCargoLock { lockFile = "${sunbird}/plugins/Cargo.lock"; })
        (pkgs.rustPlatform.importCargoLock {
          lockFile = "${rustSrc}/lib/rustlib/src/rust/library/Cargo.lock";
        })
      ];
    };
    buildPhase = ''
      runHook preBuild
      "$PLUGIN_PACK" ${lib.escapeShellArgs (map (name: "plugins/${name}") enabledLocal)} --out web/plugins
      runHook postBuild
    '';
  });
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
  home.packages = [ phoenix ];
  xdg.autostart.entries = [
    (replaceDesktopItem phoenix "discord-phoenix.desktop" "discord-phoenix --start-minimized")
  ];

  xdg.mimeApps.defaultApplications."x-scheme-handler/discord" = "discord-phoenix.desktop";
  xdg.configFile."handlr/handlr.toml".text = /* toml */ ''
    [[handlers]]
    exec = "${openDiscordLink} %u"
    regexes = ['^https://(www\.)?discord\.com/.*']
  '';

  xdg.dataFile =
    lib.genAttrs' enabled (
      name:
      lib.nameValuePair "${sunbirdDir}/plugins/${name}.wasm" {
        source = releasedPlugins.${name} or "${pluginBundles}/plugins/${name}.wasm";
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
