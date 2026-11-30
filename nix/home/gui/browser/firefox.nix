{ pkgs, ... }:
let
  nix-snowflake-svg = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake.svg";
in
{
  imports = [ ./firefox-extra-prefs.nix ];

  # custom.firefox.unsignedExtensions = with pkgs; [ flakePackages.pierre-github ];

  #? firefox pwa, if I ever need it
  # programs.firefoxpwa.enable = true;
  programs.firefox = {
    enable = true;
    nativeMessagingHosts = with pkgs; [
      kdePackages.plasma-browser-integration
      #? firefox pwa, if I ever need it
      # firefoxpwa
    ];
    # https://github.com/tupakkatapa/mozid
    # nix run --override-input nixpkgs nixpkgs github:tupakkatapa/mozid -- '<url>'
    policies = {
      AppAutoUpdate = false;
      BackgroundAppUpdate = false;
      DisablePocket = true;
      DisableTelemetry = true;
      DontCheckDefaultBrowser = true;
      HardwareAcceleration = true;

      #? disable first-run and post-update pages
      OverrideFirstRunPage = "";
      OverridePostUpdatePage = "";
      UserMessaging = {
        WhatsNew = false;
        ExtensionRecommendations = false;
        FeatureRecommendations = false;
        UrlbarInterventions = false;
        SkipOnboarding = true;
      };
    };
    policies.ExtensionSettings =
      let
        extension = shortId: uuid: {
          name = uuid;
          value = {
            install_url = "https://addons.mozilla.org/firefox/downloads/latest/${shortId}/latest.xpi";
            installation_mode = "normal_installed";
          };
        };
      in
      builtins.listToAttrs [
        (extension "plasma-integration" "plasma-browser-integration@kde.org")
        (extension "pwas-for-firefox" "firefoxpwa@filips.si")
        (extension "sidebery" "{3c078156-979c-498b-8990-85f7987dd929}")
        (extension "ublock-origin" "uBlock0@raymondhill.net") # https://ublockorigin.com
        #? or https://adnauseam.io
        (extension "keepassxc-browser" "keepassxc-browser@keepassxc.org")
        (extension "zeroomega" "suziwen1@gmail.com") # https://github.com/zero-peak/ZeroOmega
        (extension "darkreader" "addon@darkreader.org") # https://darkreader.org/
        (extension "violentmonkey" "{aecec67f-0d10-4fa7-b7c7-609a2db280cf}") # https://violentmonkey.github.io/
        (extension "videospeed" "{7be2ba16-0f1e-4d93-9ebc-5164397477a9}") # https://github.com/codebicycle/videospeed
        #? - mpv like shortcuts
        #?   - `[` - decrease
        #?   - `]` - increase
        #?   - `\` - reset

        #? youtube
        (extension "sponsorblock" "sponsorBlocker@ajay.app") # https://sponsor.ajay.app
        (extension "return-youtube-dislikes" "{762f9885-5a13-4abd-9c77-433dcd38b8fd}") # https://www.returnyoutubedislike.com/
        (extension "youtube-auto-hd-fps" "avi6106@gmail.com") # https://github.com/avi12/youtube-auto-hd
        #? set 720p for youtube music

        (extension "search_by_image" "{2e5ff8c8-32fe-46d0-9fc8-6b8986621f3c}") # https://github.com/dessant/search-by-image
        (extension "ruffle_rs" "{b5501fd1-7084-45c5-9aa6-567c2fcf5dc6}") # https://ruffle.rs/
        (extension "clipboard2file" "{7343f7d1-e6ef-4d8a-8449-d4c18850f559}") # https://github.com/clipboard2file/clipboard2file
        (extension "user-agent-string-switcher" "{a6c4a591-f1b2-4f03-b3ff-767e5bedf4e7}") # https://github.com/ray-lothian/UserAgent-Switcher
        (extension "2910149" "zakilo@syrnikovpavel.ru")
        (extension "firefox-color" "FirefoxColor@mozilla.com")
        (extension "gif-controls" "{69c2e11d-9cf2-44fa-85f2-a299dc027d77}")
        (extension "cookies-txt" "{12cf650b-1822-40aa-bff0-996df6948878}")
        (extension "vicinae" "firefox@vicinae.com")
        # TODO: research
        # (extension "languagetool" "languagetool-webextension@languagetool.org")
        # (extension "umatrix" "uMatrix@raymondhill.net")
        # (extension "clearurls" "{74145f27-f039-47ce-a470-a662b129930a}")
        #? https://github.com/refined-github/refined-github
        #? https://github.com/vknext/vk-classic-feed
        #? https://selectorgadget.com
        #? or https://github.com/hermit-crab/ScrapeMate
        #? skip bitly like sites -- https://github.com/FastForwardTeam/FastForward
        #? grammar check -- https://languagetool.org/services#browsers
      ];
    policies."3rdparty".Extensions = {
      #! wl-paste | nix run nixpkgs#yaml2nix -- /dev/stdin | nix run nixpkgs#nixfmt -- - | wl-copy
      "uBlock0@raymondhill.net" = {
        #? Back up to file...
        #? moz-extension://093a0647-97ae-405b-8215-910fe5b25fed/dashboard.html#settings.html
        adminSettings = {
          userSettings = {
            cloudStorageEnabled = true;
            externalLists = "https://filters.adtidy.org/extension/ublock/filters/3.txt";
            importedLists = [
              "https://filters.adtidy.org/extension/ublock/filters/3.txt"
            ];
          };
          #? Enable `AdGuard,ru,cookie` filters
          #? moz-extension://093a0647-97ae-405b-8215-910fe5b25fed/dashboard.html#3p-filters.html
          selectedFilterLists = [
            "user-filters"
            "ublock-filters"
            "ublock-badware"
            "ublock-privacy"
            "ublock-quick-fixes"
            "ublock-unbreak"
            "easylist"
            "adguard-generic"
            "adguard-mobile"
            "easyprivacy"
            "adguard-spyware-url"
            "urlhaus-1"
            "plowe-0"
            "fanboy-cookiemonster"
            "ublock-cookies-easylist"
            "adguard-cookies"
            "ublock-cookies-adguard"
            "adguard-social"
            "adguard-mobile-app-banners"
            "adguard-other-annoyances"
            "adguard-popup-overlays"
            "adguard-widgets"
            "RUS-0"
            "RUS-1"
            "https://filters.adtidy.org/extension/ublock/filters/3.txt"
            #! https://www.reddit.com/r/uBlockOrigin/s/hS9huyXDzd
            "ublock-experimental"
          ];
          #? moz-extension://093a0647-97ae-405b-8215-910fe5b25fed/dashboard.html#1p-filters.html
          userFilters = /* adblock */ ''
            ! 2025-10-21 stop reddit translation
            ||reddit.com^$removeparam=tl

            ! 2026-09-28 https://mail.yandex.ru
            mail.yandex.*##div:has(> div > a[class*="DisableAdsButton__button"])
            !mail.yandex.*##div:has(> div > a:has-text(/Disable ads|Отключить рекламу/))
          '';
        };
      };
      #? https://github.com/mbnuqw/sidebery
      "{3c078156-979c-498b-8990-85f7987dd929}" = {
        settings = {
          markWindow = true;
          navBarInline = false;
          hideEmptyPanels = false;
          navSwitchPanelsWheel = true;
          tabsPanelSwitchActMove = true;
          previewTabs = true;
          oldBookmarksAfterSave = "del";
          snapInterval = 1;
          snapIntervalUnit = "hr";
          snapLimit = 14;
          snapLimitUnit = "day";
          snapAutoExport = true;
          hScrollAction = "switch_panels";
          onePanelSwitchPerScroll = true;
          syncSaveSettings = true;
          syncSaveCtxMenu = true;
          syncSaveStyles = true;
          syncSaveKeybindings = true;
        };
      };
      #? default
      #? https://github.com/keepassxreboot/keepassxc-browser/wiki/Managed-schema
      # "keepassxc-browser@keepassxc.org" = {
      #   settings = {
      #     afterFillSorting = "sortByMatchingCredentials";
      #     afterFillSortingTotp = "sortByRelevantEntry";
      #     autoCompleteUsernames = true;
      #     autoFillAndSend = false;
      #     autoFillRelevantCredential = false;
      #     autoFillSingleEntry = false;
      #     autoFillSingleTotp = false;
      #     autoReconnect = false;
      #     autoRetrieveCredentials = true;
      #     autoSubmit = false;
      #     bannerPosition = 1;
      #     checkUpdateKeePassXC = 0;
      #     clearCredentialsTimeout = 10;
      #     colorTheme = "system";
      #     connectionMethod = "nativemessaging";
      #     credentialSorting = "sortByGroupAndTitle";
      #     debugLogging = false;
      #     defaultGroup = "";
      #     defaultGroupAlwaysAsk = false;
      #     defaultPasskeyGroup = "";
      #     defaultPasswordManager = false;
      #     downloadFaviconAfterSave = false;
      #     passkeys = true;
      #     passkeysFallback = true;
      #     redirectAllowance = 1;
      #     saveDomainOnly = true;
      #     showGettingStartedGuideAlert = true;
      #     showGroupNameInAutocomplete = true;
      #     showLoginFormIcon = true;
      #     showLoginNotifications = true;
      #     showNotifications = true;
      #     showOTPIcon = true;
      #     showTroubleshootingGuideAlert = true;
      #     sitePreferences = [ ];
      #     useCompactMode = false;
      #     useMonochromeToolbarIcon = false;
      #     useObserver = true;
      #     usePasswordGeneratorIcons = false;
      #     usePredefinedSites = true;
      #   };
      # };
    };
    profiles = {
      default = {
        id = 0;
        isDefault = true;
        settings = {
          #? examples
          # about:config
          # https://github.com/oddlama/nix-config/blob/f47d977efc640a669a273d896fa2a1ad6e6a9e4f/users/myuser/graphical/firefox.nix#L61
          # https://gist.github.com/lassekongo83/7026910c6a277d5d9cf37989d83e9f6d

          #? synced across devices via Firefox Sync (services.sync.prefs.sync.*)
          "general.autoScroll" = true; # middle click scroll
          "browser.ctrlTab.sortByRecentlyUsed" = true; # mru ^Tab
          "browser.startup.page" = 3; # resume previous session on startup
          "browser.contentblocking.category" = "strict";
          "intl.accept_languages" = "en,ru";
          "privacy.clearOnShutdown_v2.formdata" = true;
          #? new tab page / top sites
          "browser.newtabpage.activity-stream.showSponsored" = false;
          "browser.newtabpage.activity-stream.showSponsoredTopSites" = false;
          "browser.newtabpage.activity-stream.feeds.section.topstories" = false;
          "browser.newtabpage.activity-stream.topSitesRows" = 2;
          "browser.newtabpage.pinned" = builtins.toJSON [
            {
              url = "https://github.com/";
              label = "GitHub";
            }
            {
              url = "https://gemini.google.com/";
              label = "Gemini";
            }
            {
              url = "https://claude.ai/new";
              label = "Claude";
            }
            {
              url = "https://2ip.io/";
              label = "Get IP";
            }
            {
              url = "https://music.youtube.com/";
              label = "Music";
            }
          ];

          "widget.use-xdg-desktop-portal.file-picker" = 1;
          "middlemouse.paste" = false; # middle click scroll
          "browser.translations.neverTranslateLanguages" = "ru";
          "browser.translations.mostRecentTargetLanguages" = "en,ru";
          "browser.aboutConfig.showWarning" = false;
          "browser.warnOnQuitShortcut" = false;
          "findbar.highlightAll" = true;
          "browser.download.autohideButton" = false;
          # "devtools.chrome.enabled" = true; # Allow executing JS in the dev console
          # "browser.uitour.enabled" = false; # no tutorial please
          "browser.uidensity" = 1;
          "layers.acceleration.force-enabled" = true;
          "gfx.webrender.all" = true;
          "gfx.webrender.enabled" = true;
          "layout.css.backdrop-filter.enabled" = true;
          "svg.context-properties.content.enabled" = true;

          #? disable ads and telemetry for privacy reasons
          "toolkit.telemetry.archive.enabled" = false;
          "toolkit.telemetry.enabled" = false; # enforced by nixos
          "toolkit.telemetry.server" = "";
          "toolkit.telemetry.unified" = false;
          "extensions.webcompat-reporter.enabled" = false; # don't report compatibility problems to mozilla
          "datareporting.policy.dataSubmissionEnabled" = false;
          "datareporting.healthreport.uploadEnabled" = false;
          "browser.ping-centre.telemetry" = false;
          "browser.urlbar.eventTelemetry.enabled" = false; # (default)
          "browser.send_pings" = false;
          "browser.send_pings.require_same_origin" = true;

          #? network and anti-tracking
          "network.trr.mode" = 5; # disable doh, resolve via system dns
          "doh-rollout.disable-heuristics" = true;
          "doh-rollout.skipHeuristicsCheck" = true;
          "network.http.referer.disallowCrossSiteRelaxingDefault.top_navigation" = true; # prevent loose referer on cross-site jumps
          "privacy.fingerprintingProtection" = true; # fpp, lighter alternative to rfp
          "privacy.query_stripping.enabled" = true; # strip utm/tracking query params from urls
          "privacy.query_stripping.enabled.pbmode" = true;
          "privacy.trackingprotection.emailtracking.enabled" = true;
          "privacy.trackingprotection.socialtracking.enabled" = true;
          "privacy.bounceTrackingProtection.mode" = 1; # purge storage on bounce tracker redirect

          #? https://wiki.nixos.org/wiki/Accelerated_Video_Playback#NVIDIA
          "media.ffmpeg.vaapi.enabled" = true;
          "media.hardware-video-decoding.force-enabled" = true;
          "media.rdd-ffmpeg.enabled" = true;
          "gfx.x11-egl.force-enabled" = true;
          "widget.dmabuf.force-enabled" = true;

          #? https://www.reddit.com/r/FirefoxCSS/wiki/index/tutorials/
          "toolkit.legacyUserProfileCustomizations.stylesheets" = true;

          #? https://developer.puter.com/labs/firefox-wasm/
          "javascript.options.wasm_js_promise_integration" = true;

          "media.videocontrols.picture-in-picture.enable-when-switching-tabs.enabled" = true;

          #? devtools
          "devtools.netmonitor.persistlog" = true; # keep network requests across reloads
        };

        # visit
        # about:debugging#/runtime/this-firefox
        # click inspect on extension you want to take settings
        # `await browser.storage.local.getKeys()`
        # `await browser.storage.local.get()`
        # extensions.settings.<name>.settings
        #? examples
        # https://github.com/dot013/nix/blob/766d2293f44d7781ec4852655571d18c98929647/home/guz-lite/browser.nix#L85
        # https://github.com/xarvex/dotfyls/blob/2dc848d0fc40809fc800ea414bcdd02bd9b24ee9/modules/home/browsers/firefox/extensions/canvasblocker.nix
        # https://github.com/iawaknahc/dotfiles/blob/00ac870113c68ce899f6b308471e4970db8ffaaa/home-manager/firefox/default.nix#L46

        # hide tab bar because we have tree style tabs
        #? https://mrotherguy.github.io/firefox-csshacks/?file=hide_tabs_toolbar_v2.css
        userChrome =
          let
            iconsCount = 5;
            size = toString (2 + iconsCount * 32 + 2);
          in
          ''
            @import "${
              pkgs.fetchurl {
                url = "https://raw.githubusercontent.com/MrOtherGuy/firefox-csshacks/9bb5b59e3ad2b42483731203d51f6cb758fa6cb5/chrome/hide_tabs_toolbar_v2.css";
                hash = "sha256-xP2UqInVthDB67/hU9/rY1jEYXJs+R+i1qDn3LVts6Y=";
              }
            }";

            #sidebar-container {
              display: none !important;
            }
            #sidebar-panel-header {
              display: none !important;
            }
            #sidebar-box {
              padding-inline-start: 0 !important;
              width: ${size}px !important;
              min-width: ${size}px !important;
              max-width: ${size}px !important;
            }
            #sidebar-splitter {
              display: none !important;
            }
          '';

        search = {
          force = true;
          default = "google";
          privateDefault = "google";
          # TODO: steal: https://github.com/Bwc9876/nix-conf/blob/8caed4590cd7981933a0833d59d0dac1c9ab90d5/home/firefox.nix#L84
          engines = {
            # builtins only supports adding alias or hiding
            google.metaData.alias = "g";
            # tabs.metaData.alias = "t"; #! tabs doesn't work for some reason!!!
            bing.metaData.hidden = true;
            "Google Exact" = {
              urls = [
                {
                  template = "https://www.google.com/search";
                  params = [
                    {
                      name = "q";
                      value = ''"{searchTerms}"'';
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://www.google.com/favicon.ico";
              definedAliases = [ "gg" ];
            };
            "Google Translate" = {
              urls = [
                {
                  template = "https://translate.google.com/details";
                  params = [
                    {
                      name = "sl";
                      value = "auto";
                    }
                    {
                      name = "tl";
                      value = "ru";
                    }
                    {
                      name = "text";
                      value = "{searchTerms}";
                    }
                    {
                      name = "op";
                      value = "translate";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://translate.google.com/favicon.ico";
              definedAliases = [ "tr" ];
            };
            #? search engines are now referenced by id instead of by name, use 'youtube' instead of 'YouTube' -_-
            youtube = {
              urls = [
                {
                  template = "https://www.youtube.com/results";
                  params = [
                    {
                      name = "search_query";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://www.google.com/s2/favicons?sz=32&domain=youtube.com";
              definedAliases = [ "y" ];
            };
            "Nix Packages" = {
              urls = [
                {
                  template = "https://search.nixos.org/packages";
                  params = [
                    {
                      name = "channel";
                      value = "unstable";
                    }
                    {
                      name = "query";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              icon = nix-snowflake-svg;
              definedAliases = [ "pac" ];
            };
            "Nix Options" = {
              urls = [
                {
                  template = "https://search.nixos.org/options";
                  params = [
                    {
                      name = "channel";
                      value = "unstable";
                    }
                    {
                      name = "query";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              icon = nix-snowflake-svg;
              definedAliases = [ "opt" ];
            };
            "Home Manager Options" = {
              urls = [
                {
                  template = "https://search.nixos.org/options";
                  params = [
                    {
                      name = "channel";
                      value = "unstable";
                    }
                    {
                      name = "source";
                      value = "home_manager";
                    }
                    {
                      name = "query";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              icon = nix-snowflake-svg;
              definedAliases = [ "hom" ];
            };
            "NixOS Wiki" = {
              urls = [
                {
                  template = "https://wiki.nixos.org/w/index.php";
                  params = [
                    {
                      name = "search";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              icon = nix-snowflake-svg;
              definedAliases = [ "wik" ];
            };
            "NixOS Hydra" = {
              urls = [
                {
                  template = "https://hydra.nixos.org/jobset/nixos/trunk-combined/latest-eval";
                  params = [
                    {
                      name = "filter";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              icon = nix-snowflake-svg;
              definedAliases = [ "hyd" ];
            };
            "Noogle" = {
              urls = [
                {
                  template = "https://noogle.dev/q";
                  params = [
                    {
                      name = "term";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              icon = nix-snowflake-svg;
              definedAliases = [ "ng" ];
            };
            "scoop.sh" = {
              urls = [ { template = "https://scoop.sh/#/apps?q={searchTerms}"; } ];

              iconMapObj."32" = "https://scoop.sh/favicon.ico";
              definedAliases = [ "sc" ];
            };
            "Anime" = {
              urls = [
                {
                  template = "https://site.yummyani.me/search";
                  params = [
                    {
                      name = "word";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://site.yummyani.me/favicon.ico";
              definedAliases = [ "a" ];
            };
            "Shikimori" = {
              urls = [
                {
                  template = "https://shiki.one/animes";
                  params = [
                    {
                      name = "search";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://shikimori.one/favicon.ico";
              definedAliases = [ "aa" ];
            };
            "RuTracker" = {
              urls = [
                {
                  template = "https://rutracker.org/forum/tracker.php";
                  params = [
                    {
                      name = "nm";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://rutracker.org/favicon.ico";
              definedAliases = [ "ru" ];
            };
            # TODO: not working due to url escapism
            "Web Archive Wayback" = {
              urls = [ { template = "https://web.archive.org/web/*/{searchTerms}"; } ];
              iconMapObj."32" = "https://web-static.archive.org/_static/images/archive.ico";
              definedAliases = [ "ar" ];
            };
            "Web Archive Is" = {
              urls = [ { template = "https://archive.is/{searchTerms}"; } ];
              iconMapObj."32" = "https://archive.is/favicon.ico";
              definedAliases = [ "arr" ];
            };
            "Grok" = {
              urls = [
                {
                  template = "https://grok.com";
                  params = [
                    {
                      name = "q";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://grok.com/images/favicon-dark.png";
              definedAliases = [ "gr" ];
            };
            # needs violentmonkey script
            "Gemini" = {
              urls = [
                {
                  template = "https://gemini.google.com/app";
                  params = [
                    {
                      name = "q";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              iconMapObj."32" =
                "https://www.gstatic.com/lamda/images/gemini_sparkle_aurora_33f86dc0c0257da337c63.svg";
              definedAliases = [ "ge" ];
            };
            # TODO: needs violentmonkey script which doesn't exist yet
            "Claude" = {
              urls = [
                {
                  template = "https://claude.ai/new";
                  params = [
                    {
                      name = "q";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://claude.ai/favicon.svg";
              definedAliases = [ "cl" ];
            };
            "GitHub" = {
              urls = [
                {
                  template = "https://github.com/search";
                  params = [
                    {
                      name = "q";
                      value = "{searchTerms}";
                    }
                    {
                      name = "type";
                      value = "code";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://github.com/favicons/favicon.svg";
              definedAliases = [
                "gi"
                "gh"
              ];
            };
            "GitHub Nix" = {
              urls = [
                {
                  template = "https://github.com/search";
                  params = [
                    {
                      name = "q";
                      value = "lang:nix {searchTerms}";
                    }
                    {
                      name = "type";
                      value = "code";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://github.com/favicons/favicon.svg";
              definedAliases = [ "gin" ];
            };
            "GitHub NixPkgs" = {
              urls = [
                {
                  template = "https://github.com/search";
                  params = [
                    {
                      name = "q";
                      value = "repo:NixOS/nixpkgs {searchTerms}";
                    }
                    {
                      name = "type";
                      value = "code";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://github.com/favicons/favicon.svg";
              definedAliases = [ "nixp" ];
            };
            "Ozon" = {
              urls = [
                {
                  template = "https://www.ozon.ru/search";
                  params = [
                    {
                      name = "text";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://www.ozon.ru/favicon.ico";
              definedAliases = [ "oz" ];
            };
            "Yandex Maps" = {
              urls = [
                {
                  template = "https://yandex.ru/maps";
                  params = [
                    {
                      name = "mode";
                      value = "search";
                    }
                    {
                      name = "text";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];

              iconMapObj."32" = "https://yandex.ru/maps/favicon.svg";
              definedAliases = [ "ym" ];
            };

            #? it won't work for some strange google reason
            # "YouTube History" = {
            #   urls = [
            #     {
            #       template = "https://www.youtube.com/feed/history";
            #       params = [
            #         {
            #           name = "query";
            #           value = "{searchTerms}";
            #         }
            #       ];
            #     }
            #   ];

            #   definedAliases = [ "yh" ];
            # };
          };
        };
      };
    };
  };
}
