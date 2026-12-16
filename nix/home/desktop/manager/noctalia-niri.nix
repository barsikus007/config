{
  lib,
  pkgs,
  config,
  options,
  flakePath,
  ...
}:
#? https://github.com/noctalia-dev/noctalia
let
  meta = import ../meta.nix;

  nixos_logo = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake.svg";

  systemctl = lib.getExe' pkgs.systemd "systemctl";
  busctl = lib.getExe' pkgs.systemd "busctl";
  sleep = lib.getExe' pkgs.coreutils "sleep";

  focused-app-volume = lib.getExe (
    pkgs.writeShellApplication {
      name = "focused-app-volume";
      runtimeInputs = with pkgs; [
        jq
        pipewire
        procps
        util-linux
        wireplumber
      ];
      text = ''
        case "$1" in
          (up) volume=25%+ ;;
          (down) volume=25%- ;;
          (reset) volume=100% ;;
          (*) exit 2 ;;
        esac

        pid=$(get-focused-window-pid)
        [[ $pid =~ ^[1-9][0-9]*$ ]] || exit 0

        # serialize relative updates from adjacent scroll steps
        exec 9>"$XDG_RUNTIME_DIR/focused-app-volume.lock"
        flock --timeout 0.5 9 || exit 0

        stream_ids=$(pw-dump --no-colors | jq --raw-output --arg pid "$pid" \
          --rawfile processes <(ps --user "$UID" --no-headers --format pid,ppid) '
            (reduce ($processes | splits("\n") | [scan("[0-9]+")] | select(length == 2)) as [$child, $parent]
              ({}; .[$child] = $parent)) as $parents
            | def belongs_to_app($candidate):
                ($candidate | tostring) as $key
                | if $key == $pid then true
                  elif $parents[$key] == null then false
                  else belongs_to_app($parents[$key])
                  end;
              (reduce (.[] | select(.type == "PipeWire:Interface:Client")) as $client
                ({}; .[$client.id | tostring] = $client.info.props)) as $clients
              | .[]
              | select(.info.props["media.class"] == "Stream/Output/Audio")
              | .info.props as $props
              | $clients[$props["client.id"] | tostring] as $client
              | select(belongs_to_app($props["application.process.id"]
                  // $client["application.process.id"] // $client["pipewire.sec.pid"]))
              | .id
          ')
        [[ -n $stream_ids ]] || exit 0

        while read -r id; do
          wpctl set-volume --limit ${
            if config.programs.noctalia.settings.audio.enable_overdrive then "1.5" else "1.0"
          } "$id" "$volume" || continue
        done <<< "$stream_ids"
      '';
    }
  );

  raise-active-player = lib.getExe (
    pkgs.writeShellApplication {
      name = "raise-active-player";
      runtimeInputs = with pkgs; [
        jq
        systemd
      ];
      text = ''
        bus_name=$(
          busctl --user --json=short call dev.noctalia.Mpris /dev/noctalia/Mpris dev.noctalia.Mpris GetActivePlayer 2>/dev/null \
            | jq --raw-output 'if .data[0] then .data[1].bus_name.data // empty else empty end'
        )
        if [[ -z $bus_name ]]; then
          bus_name=$(
            busctl --user --json=short call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ListNames 2>/dev/null \
              | jq --raw-output '[.data[0][] | select(startswith("org.mpris.MediaPlayer2.firefox."))][0] // empty'
          )
        fi
        [[ -n $bus_name ]] || exit 0
        exec busctl --user call "$bus_name" /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2 Raise
      '';
    }
  );

  #? Ctrl+V, except a copied video first offers to become a GIF
  smart-paste = lib.getExe (
    pkgs.writeShellApplication {
      name = "smart-paste";
      runtimeInputs = with pkgs; [
        config.programs.niri.package
        config.programs.vicinae.package
        file
        flakePackages.video-to-gif
        jq
        libnotify
        wl-clipboard
        ydotool
      ];
      text = ''
        export YDOTOOL_SOCKET=''${YDOTOOL_SOCKET:-/run/ydotoold/socket}

        paste() {
          #? let focus come back from the menu
          sleep 0.2
          #? niri fires the bind on press, so the held Mod and Shift would turn Ctrl+V into Ctrl+Shift+Mod+V
          ydotool key 125:0 126:0 42:0 54:0 29:1 47:1 47:0 29:0
        }

        file_uri() {
          jq --null-input --raw-output --arg file "$1" '"file://" + ($file | split("/") | map(@uri) | join("/"))'
        }

        focused_window() { niri msg --json focused-window | jq '.id'; }

        types=$(wl-paste --list-types 2>/dev/null || true)
        src="" form=""
        if grep --quiet --line-regexp text/uri-list <<<"$types"; then
          mapfile -t uris < <(wl-paste --type text/uri-list | tr --delete '\r' | grep --invert-match --extended-regexp '^(#|$)')
          if [[ ''${#uris[@]} -eq 1 && ''${uris[0]} == file://* ]]; then
            path=''${uris[0]#file://}
            src=$(printf '%b' "''${path//%/\\x}")
            form=uri
          fi
        elif video_type=$(grep --max-count=1 '^video/' <<<"$types"); then
          form=bytes
        elif text=$(wl-paste --type text --no-newline 2>/dev/null) && [[ $text == /* && $text != *$'\n'* ]]; then
          src=$text form=text
        fi
        if [[ $form == uri || $form == text ]] \
          && [[ ! -f $src || $(file --brief --dereference --mime-type -- "$src") != video/* ]]; then
          form=""
        fi
        if [[ -z $form ]]; then
          paste
          exit
        fi

        window=$(focused_window)
        label=''${src:+$(basename "$src")}
        choice=$(printf '%s\n' "Paste as GIF" "Paste as Telegram GIF" "Paste as is" \
          | vicinae dmenu --navigation-title "Smart Paste" --placeholder "''${label:-$video_type}" \
            --no-section --no-quick-look --no-footer || true)
        case $choice in
          ("Paste as GIF") mode=gif ;;
          ("Paste as Telegram GIF") mode=telegram ;;
          ("Paste as is")
            paste
            exit
            ;;
          (*) exit 0 ;;
        esac

        if [[ $form == bytes ]]; then
          src=$(mktemp --tmpdir="''${XDG_RUNTIME_DIR:-''${TMPDIR:-/tmp}}" --suffix=.video smart-paste.XXXXXXXX)
          trap 'rm --force "$src"' EXIT
          wl-paste --no-newline --type "$video_type" >"$src"
        fi
        gif=$(video-to-gif "--$mode" "$src")
        #? Telegram reads the file URI when sending, not the MP4 bytes on paste
        [[ $mode == telegram ]] && form=uri
        case $form in
          (uri) file_uri "$gif" | wl-copy --type text/uri-list ;;
          (text) wl-copy -- "$gif" ;;
          (bytes)
            trap 'rm --force "$src" "$gif"' EXIT
            wl-copy --type image/gif <"$gif"
            ;;
        esac

        if [[ $(focused_window) == "$window" ]]; then
          paste
        else
          notify-send --app-name="Smart Paste" --icon=image-x-generic \
            "GIF copied to clipboard" "Focus changed during conversion, paste it manually" || true
        fi
      '';
    }
  );
in
{
  # imports = [ ../sound/theme.nix ];
  programs.niri.settings = {
    binds =
      with config.lib.niri.actions;
      let
        noctalia-ipc = spawn "noctalia" "msg";
      in
      {
        "Mod+F1" = {
          hotkey-overlay.title = "Show Important Hotkeys";
          action = noctalia-ipc "panel-toggle" "kenn/keybind-cheatsheet:cheatsheet";
        };
        "Alt+Space" = {
          hotkey-overlay.title = "Toggle Application Launcher";
          action = noctalia-ipc "panel-toggle" "launcher";
        };
        "Mod+Alt+I" = {
          hotkey-overlay.title = "Toggle Settings";
          action = noctalia-ipc "settings-toggle";
        };
        "Ctrl+Alt+Delete" = {
          hotkey-overlay.title = "Toggle Power Menu";
          action = noctalia-ipc "panel-toggle" "session";
          allow-when-locked = true;
        };

        "XF86AudioRaiseVolume" = {
          allow-when-locked = true;
          action = noctalia-ipc "volume-up";
        };
        "XF86AudioLowerVolume" = {
          allow-when-locked = true;
          action = noctalia-ipc "volume-down";
        };
        "XF86AudioMute" = {
          allow-when-locked = true;
          action = noctalia-ipc "volume-mute";
        };
        "XF86AudioMicMute" = {
          allow-when-locked = true;
          action = noctalia-ipc "mic-mute";
        };
        "Alt+XF86AudioRaiseVolume" = {
          allow-when-locked = true;
          action = noctalia-ipc "mic-volume-up";
        };
        "Alt+XF86AudioLowerVolume" = {
          allow-when-locked = true;
          action = noctalia-ipc "mic-volume-down";
        };
        "XF86AudioPlay" = {
          allow-when-locked = true;
          action = noctalia-ipc "media" "toggle";
        };
        "XF86AudioStop" = {
          allow-when-locked = true;
          action = noctalia-ipc "media" "stop";
        };
        "XF86AudioPrev" = {
          allow-when-locked = true;
          action = noctalia-ipc "media" "previous";
        };
        "XF86AudioNext" = {
          allow-when-locked = true;
          action = noctalia-ipc "media" "next";
        };
        "XF86MonBrightnessUp" = {
          allow-when-locked = true;
          action = noctalia-ipc "brightness-up" "*";
        };
        "XF86MonBrightnessDown" = {
          allow-when-locked = true;
          action = noctalia-ipc "brightness-down" "*";
        };

        "Alt+Print" = {
          action = noctalia-ipc "screenshot-region";
        };
        "Shift+Print" = {
          action.spawn-sh = "sleep 1 && noctalia msg screenshot-region";
        };
        "Mod+Shift+Print" = {
          action = noctalia-ipc "screenshot-fullscreen" "pick";
        };

        "Mod+V" = {
          hotkey-overlay.title = "Toggle Clipboard Manager";
          action = noctalia-ipc "panel-toggle" "clipboard";
        };
        "Mod+Ctrl+Shift+V" = {
          hotkey-overlay.title = "Paste, Offering GIF for Videos";
          action = spawn smart-paste;
        };
        #? "Mod+Period"
        "Mod+Semicolon" = {
          hotkey-overlay.title = "Toggle Emoji Picker 🤓";
          action = noctalia-ipc "panel-toggle" "launcher" "/emo";
        };
      }
      // lib.attrsets.optionalAttrs config.custom.isAsus {
        "XF86Launch4" = {
          hotkey-overlay.title = "Cycle Power Profiles";
          action = noctalia-ipc "power-cycle";
        };
      };
  };
  #? niri uses the KDE theme files but has no Plasma session to reload
  home.activation.stylixLookAndFeel = lib.mkForce "";

  programs.noctalia = {
    enable = true;
    systemd.enable = true;
    settings = {
      #? https://github.com/noctalia-dev/noctalia/blob/main/example.toml
      #? code --reuse-window ~/.local/state/noctalia/settings.toml
      hooks = {
        session_locked = lib.concatStringsSep "; " [
          "${systemctl} --user --no-block restart suspend-after-lock.service"
        ];
        session_unlocked = lib.concatStringsSep "; " (
          [
            "${systemctl} --user --no-block stop suspend-after-lock.service"
          ]
          ++ lib.optional (
            config.systemd.user.services ? gsr-ui-monitor-hotplug
          ) "${systemctl} --user --no-block start gsr-ui-monitor-hotplug.service"
        );
      };
      audio = {
        enable_sounds = true;
        enable_overdrive = true;
        sound_theme = "custom";
        sound_volume = 1.0;
      };
      bar = {
        order = [ "main" ];
        main = {
          capsule = true;
          margin_ends = 0;
          padding = 4;
          start = [
            "control-center"
            "cpu"
            "ram"
            "group:tools"
            "active_window"
          ];
          center = [ "taskbar" ];
          end = [
            "group:media"
            "group:tray"
          ];
          capsule_group = [
            {
              id = "tools";
              members = [
                "ogurez/gsr-indicator:indicator"
                "alexander/screen-toolkit:widget"
                "thepunkoff/pomodoro:widget"
                "pozzoo/hassio:status"
                "demencia89/androidconnect:bar"
              ];
            }
            {
              id = "media";
              members = [
                "music_button"
                "media"
              ];
            }
            {
              id = "tray";
              members = [
                "tray"
                "privacy"
                "notifications"
                "network"
                "bluetooth"
                "brightness"
                "volume"
                "battery"
                "keyboard_layout"
                "clock"
              ];
              widget_spacing = 12;
            }
          ];
        };
      };
      battery.warning_threshold = 30;
      brightness.enable_ddcutil = true;
      control_center.sidebar = "full";
      dock = {
        enabled = true;
        launcher_custom_image = nixos_logo;
        launcher_position = "start";
        pinned = meta.dock;
        reserve_space = false;
        show_dots = true;
        smart_auto_hide = true;
      };
      idle = {
        pre_action_fade_seconds = 5;
        behavior_order = [
          "lock"
          "screen-off"
        ];
        behavior = {
          "lock" = {
            enabled = true;
            action = "lock";
            timeout = 900.0;
          };
          "screen-off" = {
            enabled = true;
            action = "screen_off";
            locked_timeout = 60.0;
            timeout = 600.0;
          };
        };
      };
      #? to make this work, add `api.noctalia.dev` to PBR
      location.auto_locate = true;
      lockscreen = {
        blurred_desktop = true;
        dnd = true;
        transition_duration = 1000;
      };
      #? login_box'es sets automatically
      lockscreen_widgets =
        let
          monitors = {
            "eDP-1" = {
              width = 1920;
              height = 1080;
            };
            "HDMI-A-1" = {
              width = 2560;
              height = 1440;
            };
          };
          mkWidgets =
            output:
            { width, height }:
            {
              "clock@${output}" = {
                type = "clock";
                inherit output;
                cx = width / 2.0;
                cy = height / 6.0;
                settings = {
                  center_text = true;
                  format = "{:%d %b %Y\\n%H:%M:%S}";
                };
              };
              "visualizer@${output}" = {
                type = "fancy_audio_visualizer";
                inherit output;
                cx = width / 2.0;
                cy = height / 2.0;
                settings.visualization_mode = "all";
              };
            };
        in
        {
          enabled = true;
          widget = lib.foldl' (acc: w: acc // w) { } (lib.mapAttrsToList mkWidgets monitors);
        };
      notification = {
        filter_order = [ "gpu-screen-recorder" ];
        filter.gpu-screen-recorder = {
          enabled = true;
          match = "GPU Screen Recorder";
          play_sound = false;
          save_history = false;
        };
      };
      osd = {
        position = "top_right";
        kinds = {
          lock_keys = false;
          media = false;
        };
      };
      #? https://noctalia.dev/plugins/community/screen-toolkit
      plugin_settings."alexander/screen-toolkit" = {
        selected-ocr-lang = "eng+rus";
        record-audio-out = true;
        record-audio-in = true;
        record-fps = 144;
        record-codec = "hevc";
        record-copy-to-clipboard = true;
      };
      #? https://noctalia.dev/plugins/community/hassio
      plugin_settings."pozzoo/hassio" = {
        #? https://www.yeelight.com/en_US/developer
        entity_manager_open_near_click = true;
        entity_manager_placement = "attached";
      };
      plugins = {
        enabled = [
          "ogurez/gsr-indicator"
          "noctalia/kaomoji"

          "whyoolw/sharednd"
          "kenn/keybind-cheatsheet"
          "thepunkoff/pomodoro"
          #? noctalia msg plugin alexander/screen-toolkit:service all toggle
          "alexander/screen-toolkit"
          "pozzoo/hassio"
          "demencia89/androidconnect"
        ];
        source = [
          {
            name = "gsr-indicator";
            kind = "path";
            location = "${flakePath}/home/desktop/manager/noctalia-plugins";
            enabled = true;
          }
          {
            name = "official";
            kind = "git";
            location = "https://github.com/noctalia-dev/official-plugins";
            enabled = true;
          }
          {
            name = "community";
            kind = "git";
            location = "https://github.com/noctalia-dev/community-plugins";
            enabled = true;
          }
        ];
      };
      shell = {
        clipboard_auto_paste = "ctrl_v";
        clipboard_image_action_command = "noctalia msg annotate {path}";
        clipboard_history_max_entries = 500;
        greeter_sync.auto_sync = true;
        keyboard_layout.custom_labels = {
          "English (US)" = "🇺🇸";
          "Russian" = "🇷🇺";
        };
        launch_apps_as_systemd_services = true;
        niri_overview_type_to_launch_enabled = true;
        panel = {
          list_item_background = true;
          open_near_click_control_center = true;
          transparency_mode = "glass";
        };
        password_style = "random";
        polkit_agent = true;
        privacy.mic_filter_regex = "^gsr-.*$";
        setup_wizard_enabled = false;
        screenshot = {
          annotate = true;
          directory = "${config.xdg.userDirs.pictures}/Screenshots";
          show_cursor = true;
        };
        screen_corners.enabled = true;
        screen_time_enabled = true;
      };
      widget = {
        control-center.custom_image = nixos_logo;
        cpu.visualization = "graph";
        ram.visualization = "graph";

        active_window.actions = {
          scroll_up = "exec ${focused-app-volume} up";
          scroll_down = "exec ${focused-app-volume} down";
          middle = "exec ${focused-app-volume} reset";
        };
        taskbar.group_by_workspace = true;

        tray = {
          drawer = true;
          pinned = [
            "Syncthing Tray"
            "Discord"
            "AyuGramDesktop"
          ];
        };
        music_button = {
          type = "custom_button";
          glyph = "music-pin";
          actions.left = "exec ${raise-active-player}";
        };
        privacy.hide_inactive = true;
        network = {
          show_label = false;
          vpn_status = "both";
        };
        battery = {
          type = "battery";
          display_mode = "graphic";
        };
        keyboard_layout = {
          type = "keyboard_layout";
          show_glyph = false;
        };
        clock = {
          type = "clock";
          format = "{:%Y-%m-%d %H:%M:%S}";
        }
        // lib.attrsets.optionalAttrs (options ? stylix) {
          font_family = config.stylix.fonts.monospace.name;
        };
      };
    };
  };
  systemd.user.services.suspend-after-lock = {
    Unit = {
      Description = "Suspend after session lock on battery";
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "simple";
      ExecStart = lib.getExe (
        pkgs.writeShellScriptBin "suspend-after-lock" ''
          while true; do
            ${sleep} 300
            if [ "$(${busctl} --system get-property org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower OnBattery)" = "b true" ]; then
              ${systemctl} suspend-then-hibernate || ${systemctl} suspend
            fi
          done
        ''
      );
    };
  };

  #? noctalia have own polkit now
  services.polkit-gnome.enable = false;
}
