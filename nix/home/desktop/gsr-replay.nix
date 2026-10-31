{
  lib,
  pkgs,
  config,
  ...
}:
let
  gsr-ui = lib.getExe pkgs.gpu-screen-recorder-ui;
  gsr-ui-cli = lib.getExe' pkgs.gpu-screen-recorder-ui "gsr-ui-cli";
  powerprofilesctl = lib.getExe' pkgs.power-profiles-daemon "powerprofilesctl";
  notify-send = lib.getExe pkgs.libnotify;
  notify = "${notify-send} --app-name=\"GPU Screen Recorder\" --icon=video-x-generic --hint=boolean:suppress-sound:true";
  niri = lib.getExe pkgs.niri;
  jq = lib.getExe pkgs.jq;
  gnused = lib.getExe pkgs.gnused;
  inherit (pkgs) coreutils;
  systemctl = lib.getExe' pkgs.systemd "systemctl";
  flock = lib.getExe' pkgs.util-linux "flock";
  pgrep = lib.getExe' pkgs.procps "pgrep";
  pkill = lib.getExe' pkgs.procps "pkill";
  gpu-screen-recorder = lib.getExe pkgs.gpu-screen-recorder;
  inherit (import ../../hosts/ROG14/ids.nix) gpu;

  #? sets $external and $external_name (the only enabled non-laptop output, empty when none or several) and $preferred
  #? (the display replay should record: the external one, else the only output, else empty) from $outputs;
  #? skip disabled outputs and the iPad stream, which has no KMS connector
  replayOutputs = ''to_entries | map(select(.value.logical != null and .key != "iPad"))'';
  parseOutputs = ''
    eval "$(${coreutils}/bin/printf '%s' "$outputs" | ${jq} --raw-output '
      ${replayOutputs} as $all |
      ($all | map(select(.key | startswith("eDP") | not))) as $ext |
      (if ($ext | length) == 1 then $ext[0] else null end) as $e |
      (if ($all | length) == 1 then $all[0].key else null end) as $only |
      (
        "external=" + ($e.key // "" | @sh),
        "external_name=" + (if $e then $e.value.make + " " + $e.value.model else "" end | @sh),
        "preferred=" + ($e.key // $only // "" | @sh)
      )
    ')"
  '';
  #? fails in power-saver, or when there are DPMS-capable displays and none of them is on
  can-record = pkgs.writeShellScript "gsr-ui-can-record" ''
    [ "$(${powerprofilesctl} get)" != "power-saver" ] || exit 1
    for d in /sys/class/drm/card*-*/dpms; do
      [ -f "$d" ] || continue
      [ "$(${coreutils}/bin/cat "$d" 2>/dev/null)" = "On" ] && exit 0
      asleep=1
    done
    [ -z "''${asleep:-}" ]
  '';
  configDir = "${config.xdg.configHome}/gpu-screen-recorder";
  configFile = "${configDir}/config_ui";

  #? force gsr-ui to bind to the primary display GPU (AMD) even when NVIDIA dGPU is awake;
  #? cardN follows probe order (vkms may take card0), so resolve the stable by-path node
  #? gsr-ui passes card_path and vendor from --info on to --list-capture-options, so rewriting --info covers both
  gpu-screen-recorder-wrapped = pkgs.writeShellScriptBin "gpu-screen-recorder" ''
    card=$(${coreutils}/bin/readlink --canonicalize-existing /dev/dri/by-path/pci-0000:${gpu.internal.pci}.0-card)
    if [ "''${1:-}" != "--info" ] || [ -z "$card" ]; then
      exec ${gpu-screen-recorder} "$@"
    fi
    ${gpu-screen-recorder} "$@" | ${gnused} \
      --expression='s@^vendor|.*@vendor|amd@' \
      --expression="s@^card_path|.*@card_path|$card@"
  '';
  slurp = lib.getExe pkgs.slurp;
  wl-copy = lib.getExe' pkgs.wl-clipboard "wl-copy";
  xdg-open = lib.getExe' pkgs.xdg-utils "xdg-open";
  video-to-gif = lib.getExe pkgs.flakePackages.video-to-gif;

  videoCodec = "hevc";
  audioCodec = "opus";

  record.videoFps = 144;

  #? audio tracks definition shared between gsr-ui json config and cli invocations
  tracks = [
    {
      name = "both";
      audio_inputs = [
        "device:default_output"
        "device:default_input"
      ];
    }
    {
      name = "output";
      audio_inputs = [ "device:default_output" ];
    }
    {
      name = "input";
      audio_inputs = [ "device:default_input" ];
    }
    {
      name = "browser";
      audio_inputs = [ "app:Firefox" ];
    }
    {
      name = "discord";
      audio_inputs = [ "app:WEBRTC VoiceEngine" ];
    }
  ];

  #? gsr-ui v3 json config format for audio_track_item
  audioTracks = map (t: {
    application_audio_invert = false;
    inherit (t) audio_inputs name;
  }) tracks;

  #? cli flags for gpu-screen-recorder
  audioCliFlags = lib.concatMapStringsSep " " (
    t: "-a \"${lib.concatStringsSep "|" ([ "name:${t.name}" ] ++ t.audio_inputs)}\""
  ) tracks;

  recordOptions = {
    advanced_view = true;
    audio_codec = audioCodec;
    audio_track_item = audioTracks;
    codec = videoCodec;
  };

  disabledHotkey = {
    key = 0;
    modifiers = 0;
  };

  #? managed subset of config_ui (json v3): activation deep-merges these keys into the file,
  #? preserving all other keys edited via the UI
  managedSettings = {
    main = {
      config_file_version = 3;
      hotkeys_enable_option = "enable_hotkeys_no_grab";
      tint_color = "intel";
      show_hide_hotkey = disabledHotkey;
    };
    screenshot = {
      take_screenshot_hotkey = disabledHotkey;
      take_screenshot_region_hotkey = disabledHotkey;
      take_screenshot_window_hotkey = disabledHotkey;
    };
    record = {
      record_options = recordOptions // {
        fps = record.videoFps;
      };
    };
    replay = {
      record_options = recordOptions // {
        fps = 60;
        video_bitrate = 20000;
      };
      time = 600;
      save_directory = "${config.home.homeDirectory}/Videos/Replays";
      only_start_replay_if_power_supply_connected = true;
    };
  };

  managedJson = pkgs.writeText "gsr-ui-managed-config.json" (builtins.toJSON managedSettings);

  #? interactive screen recording (portal or slurp region) with multi-track audio, toggle control, and clipboard copy
  record-runner = pkgs.writeShellScriptBin "gpu-screen-recorder-record" ''
    mode="''${1:-portal}"
    run_dir="''${XDG_RUNTIME_DIR:-/run/user/$(${coreutils}/bin/id --user)}"
    lock_file="$run_dir/gsr-recording.lock"
    exec 9>"$lock_file"
    ${flock} --timeout 2 9 || exit 0

    pid_file="$run_dir/gsr-recording.pid"
    info_file="$run_dir/gsr-recording.info"

    if [ -f "$pid_file" ]; then
      pid="$(${coreutils}/bin/cat "$pid_file" 2>/dev/null || true)"
      if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        target_file="$(${coreutils}/bin/cat "$info_file" 2>/dev/null || true)"

        #? finalize recording container
        kill -SIGINT "$pid" 2>/dev/null || true

        for _ in $(${coreutils}/bin/seq 1 50); do
          kill -0 "$pid" 2>/dev/null || break
          ${coreutils}/bin/sleep 0.1
        done

        kill -9 "$pid" 2>/dev/null || true

        ${coreutils}/bin/rm --force "$pid_file" "$info_file"
        exec 9>&-

        if [ -s "$target_file" ]; then
          copy_file() {
            ${jq} --null-input --raw-output --arg file "$1" '"file://" + ($file | split("/") | map(@uri) | join("/"))' \
              | ${wl-copy} --type text/uri-list
          }
          copy_file "$target_file"

          filename="$(${coreutils}/bin/basename "$target_file")"
          target_dir="$(${coreutils}/bin/dirname "$target_file")"

          action="$(${notify} \
            --expire-time=5000 \
            --action=open="Open" \
            --action=folder="Show in folder" \
            --action=gif="Copy as GIF" \
            --action=telegram="Copy as Telegram GIF" \
            "Recording saved" \
            "$filename (copied to clipboard)" 2>/dev/null || true)"

          case "$action" in
            (open)
              ${xdg-open} "$target_file" &
              ;;
            (folder)
              ${xdg-open} "$target_dir" &
              ;;
            (gif|telegram)
              gif="$(${video-to-gif} "--$action" "$target_file")" && copy_file "$gif"
              ;;
          esac
        else
          ${notify} \
            --expire-time=3000 \
            "Recording stopped" \
            "No video file was created" 2>/dev/null || true
        fi
        exit 0
      else
        ${coreutils}/bin/rm --force "$pid_file" "$info_file"
      fi
    fi

    if [ "$mode" = "region" ]; then
      region="$(${slurp} -f "%wx%h+%x+%y" 2>/dev/null || true)"
      [ -n "$region" ] || exit 0
      target_val="$region"
      start_msg="Region recording started"
    else
      target_val="portal"
      start_msg="Screen recording started"
    fi

    record_dir="${config.home.homeDirectory}/Videos/Recordings"
    ${coreutils}/bin/mkdir --parents "$record_dir"

    timestamp="$(${coreutils}/bin/date +%Y-%m-%d'_'%H_%M_%S)"
    output_file="$record_dir/Recording_$timestamp.mp4"

    #? start gsr in portal/region mode with separated audio tracks; 9>&- prevents child from inheriting the lock fd
    ${gpu-screen-recorder} \
      -w "$target_val" \
      -fm vfr \
      -f ${toString record.videoFps} \
      -k ${videoCodec} \
      -ac ${audioCodec} \
      -bm qp \
      -ffmpeg-video-opts 'qp=25' \
      -cursor yes \
      -cr limited \
      -v no \
      ${audioCliFlags} \
      -o "$output_file" 9>&- &

    gsr_pid=$!
    ${coreutils}/bin/printf '%s' "$gsr_pid" > "$pid_file"
    ${coreutils}/bin/printf '%s' "$output_file" > "$info_file"
    exec 9>&-

    (
      while kill -0 "$gsr_pid" 2>/dev/null; do
        if [ -f "$output_file" ]; then
          ${notify} \
            --expire-time=2000 \
            "Recording" \
            "$start_msg" 2>/dev/null || true
          break
        fi
        ${coreutils}/bin/sleep 0.2
      done

      while kill -0 "$gsr_pid" 2>/dev/null; do
        ${coreutils}/bin/sleep 0.5
      done

      recorded_pid="$(${coreutils}/bin/cat "$pid_file" 2>/dev/null || true)"
      if [ "$recorded_pid" = "$gsr_pid" ]; then
        ${coreutils}/bin/rm --force "$pid_file" "$info_file"
        if [ ! -s "$output_file" ]; then
          ${coreutils}/bin/rm --force "$output_file"
        fi
      fi
    ) &
  '';
in
{
  home.packages = [ record-runner ];
  systemd.user.services.gsr-ui = {
    Unit = {
      Description = "GPU Screen Recorder overlay (instant replay)";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      StartLimitIntervalSec = 30;
      StartLimitBurst = 3;
      #? do not restart or interrupt active replay buffer on home-manager switch
      X-SwitchMethod = "keep-old";
    };
    Service = {
      #? prioritize the gpu-screen-recorder wrapper and keep service commands available
      #? PATH includes /run/wrappers/bin for gsr-kms-server and gsr-global-hotkeys
      Environment = [
        "PATH=${
          lib.makeBinPath [
            gpu-screen-recorder-wrapped
            pkgs.gpu-screen-recorder-ui
            pkgs.systemd
            pkgs.coreutils
          ]
        }:/run/wrappers/bin:${config.home.profileDirectory}/bin:/run/current-system/sw/bin"
      ];
      #? login-time gate only; after that power-profiles.nix actions start/stop on profile changes
      #? also gates on DPMS: display planes must be active so KMS capture can initialize
      ExecCondition = "${can-record}";
      #? detect monitors via niri and configure target before daemon start
      ExecStartPre =
        let
          select-monitor = pkgs.writeShellScript "gsr-ui-select-monitor" ''
            #? clean up any orphaned gsr-ui instances blocking daemon startup
            if ${pkill} --exact .gsr-ui-wrapped 2>/dev/null; then
              ${coreutils}/bin/sleep 0.2
            fi

            outputs="$(${niri} msg --json outputs 2>/dev/null || true)"
            [ -n "$outputs" ] || exit 0

            ${parseOutputs}

            if [ -n "$preferred" ]; then
              target="$preferred"
              label="$target"
              [ -z "$external" ] || label="$external_name ($external)"
              ${notify} \
                --expire-time=2000 \
                "Replay" \
                "Recording display: $label" 2>/dev/null || true
            else
              actions=()
              summary="Replay"
              body="Select display to record:"
              while IFS= read -r m; do
                [ -n "$m" ] || continue
                actions+=("--action=$m=Record on $m")
              done < <(${coreutils}/bin/printf '%s' "$outputs" | ${jq} --raw-output '${replayOutputs}[] | .key')
              actions+=("--action=disable=Do not record")

              chosen="$(${notify} \
                --expire-time=5000 \
                "''${actions[@]}" \
                "$summary" \
                "$body" 2>/dev/null || true)"

              case "$chosen" in
                (disable)
                  target=""
                  ;;
                (*)
                  #? no answer: record the focused display
                  target="''${chosen:-$(${niri} msg --json focused-output 2>/dev/null | ${jq} --raw-output 'select(.name != "iPad") | .name // empty' || true)}"
                  ;;
              esac
            fi

            ${coreutils}/bin/mkdir --parents "${configDir}"
            tmp="$(${coreutils}/bin/mktemp "${configDir}/.config_ui.XXXXXX")"
            trap '${coreutils}/bin/rm --force "$tmp"' EXIT
            ${jq} -e 'type == "object"' "${configFile}" >/dev/null 2>&1 || printf '{}\n' > "${configFile}"
            ${jq} --arg target "$target" '
              if $target == "" then
                .replay.turn_on_replay_automatically_mode = "dont_turn_on_automatically"
              else
                .replay.turn_on_replay_automatically_mode = "turn_on_at_system_startup"
                | .replay.record_options.record_area_option = $target
              end
            ' "${configFile}" > "$tmp"
            ${coreutils}/bin/mv --force "$tmp" "${configFile}"
          '';
        in
        "${select-monitor}";
      ExecStart = "${gsr-ui} launch-daemon";
      #? prompt before saving replay on service stop (e.g. unplugging power);
      #? discard if timeout expires without user action
      ExecStop =
        let
          save-on-stop = pkgs.writeShellScript "gsr-ui-save-on-stop" ''
            action="$(${notify} \
              --expire-time=5000 \
              --action=default="Save replay" \
              --action=save="Save replay" \
              --action=discard="Discard" \
              "Replay" \
              "Save replay before stopping?" 2>/dev/null || true)"

            case "$action" in
              (default|save)
                ${gsr-ui-cli} replay-save || true
                ${coreutils}/bin/sleep 3
                ;;
            esac
          '';
        in
        "${save-on-stop}";
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  systemd.user.services.gsr-ui-monitor-hotplug = {
    Unit = {
      Description = "Handle monitor hotplug for GPU Screen Recorder";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart =
        let
          hotplug-script = pkgs.writeShellScript "gsr-ui-hotplug" ''
            uid="$(${coreutils}/bin/id --user)"
            lock_file="''${XDG_RUNTIME_DIR:-/run/user/$uid}/gsr-ui-hotplug.lock"
            exec 9>"$lock_file"
            ${flock} --nonblocking 9 || exit 0

            printf '%s\n' 'hotplug handler started' >&2

            restart_if_recorder_missing() {
              if ${pgrep} --full "gpu-screen-recorder -w" >/dev/null 2>&1; then
                printf '%s\n' 'recorder process matched; leaving gsr-ui running' >&2
                return
              fi

              printf '%s\n' 'no process matched gpu-screen-recorder -w; restarting gsr-ui' >&2
              printf '%s\n' 'related processes:' >&2
              ${pgrep} --list-full --full '[g]pu-screen-recorder|[g]sr-ui' >&2 || true
              ${systemctl} --user restart gsr-ui.service
            }

            #? only proceed if power profile allows recording; ignore events while all displays are in DPMS standby/sleep
            ${can-record} || exit 0

            #? start unit if inactive now that displays are awake
            if ! ${systemctl} --user is-active --quiet gsr-ui.service; then
              printf '%s\n' 'gsr-ui inactive; starting service' >&2
              ${systemctl} --user start gsr-ui.service
              exit 0
            fi

            #? allow niri and kanshi time to settle display topology
            ${coreutils}/bin/sleep 1

            outputs="$(${niri} msg --json outputs 2>/dev/null || true)"
            [ -n "$outputs" ] || exit 0

            [ -f "${configFile}" ] || exit 0

            current_target="$(${jq} --raw-output '.replay.record_options.record_area_option // ""' "${configFile}" 2>/dev/null || true)"

            ${parseOutputs}

            printf 'monitor state: current_target=%s external=%s preferred=%s\n' "$current_target" "$external" "$preferred" >&2

            if [ -z "$preferred" ] || [ "$current_target" = "$preferred" ]; then
              #? target display unchanged, check whether the recorder is running
              restart_if_recorder_missing
              exit 0
            fi

            if [ -n "$external" ]; then
              #? was recording eDP-1, but an external display connected
              label="$external"
              body="$external_name connected. Switch recording to it ($external)?"
            else
              #? was recording the external display, but it disconnected
              label="$preferred"
              body="External display disconnected. Switch recording to $preferred?"
            fi
            action="$(${notify} \
              --expire-time=5000 \
              --action=default="Switch to $label" \
              --action=switch="Switch to $label" \
              --action=keep="Keep current" \
              "Replay" \
              "$body" 2>/dev/null || true)"

            case "$action" in
              (default|switch)
                #? the restart's ExecStartPre writes the new target to the config
                printf '%s\n' 'monitor switch confirmed; restarting gsr-ui' >&2
                ${systemctl} --user restart gsr-ui.service
                ;;
            esac
          '';
        in
        "${hotplug-script}";
    };
  };

  #? gsr-ui rewrites the whole config on any settings save, so a store symlink would
  #? make UI edits unsaveable; deep-merge the managed keys in place instead (without
  #? restarting the unit to preserve the active replay buffer across activations)
  home.activation.gsrUiConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] /* shell */ ''
    final="$(${coreutils}/bin/mktemp)"
    if ${jq} -e 'type == "object"' "${configFile}" >/dev/null 2>&1; then
      ${jq} --slurpfile managed ${managedJson} '. * $managed[0]' "${configFile}" > "$final"
    else
      ${jq} '.' ${managedJson} > "$final"
    fi
    run ${coreutils}/bin/mkdir --parents "${configDir}"
    if ! ${pkgs.coreutils}/bin/cmp --silent "$final" "${configFile}" 2>/dev/null; then
      run ${pkgs.coreutils}/bin/cp "$final" "${configFile}"
    fi
    ${pkgs.coreutils}/bin/rm --force "$final"
  '';
}
