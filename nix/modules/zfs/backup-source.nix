{
  config,
  lib,
  pkgs,
  username,
  ...
}:
#! vibecoded shitscript which checks size of pending backup
let
  nasSshHost = "NAS";
  dataset = "zroot/persistent";
  target = "tank/backups/ROG14/persistent";
  remote = "admin@${nasSshHost}";
  unit = "syncoid-zroot-persistent.service";

  #? notify the desktop BEFORE a push when it's unusually big (normal hourly ~<400 MB)
  largeSendThresholdBytes = 2 * 1024 * 1024 * 1024; # ? 2 GiB

  systemctl = lib.getExe' config.systemd.package "systemctl";
  journalctl = lib.getExe' config.systemd.package "journalctl";
  zfs = lib.getExe' config.boot.zfs.package "zfs";
  ssh = lib.getExe' pkgs.openssh "ssh";
  timeout = lib.getExe' pkgs.coreutils "timeout";
  tail = lib.getExe' pkgs.coreutils "tail";
  notifySend = lib.getExe pkgs.libnotify;

  #? ExecCondition: exit 0 -> run; 1-254 -> clean skip. timeout->124, refused->1: both skip
  #? /dev/tcp is a bash builtin
  #? `ssh -G NAS` resolves hostname/port from ssh_config without connecting
  nasReachable = pkgs.writeShellScript "nas-reachable" ''
    set -euo pipefail
    host="" port=""
    while read -r k v _; do
      case "$k" in
        (hostname) host=$v ;;
        (port)     port=$v ;;
      esac
    done < <(${ssh} -G ${nasSshHost})
    exec ${timeout} 5 ${lib.getExe pkgs.bash} -c "echo > /dev/tcp/$host/$port"
  '';

  nasBackup = pkgs.writeShellScriptBin "nas-backup" ''
    set -euo pipefail
    probe() { ${nasReachable} 2>/dev/null; }

    if ! probe; then
      echo "${nasSshHost} unreachable - aborting." >&2
      exit 1
    fi

    echo "Forcing backup push to ${nasSshHost}..."
    sudo ${systemctl} start ${unit}
    exec ${journalctl} --follow --unit ${unit}
  '';

  #? runs as ExecStartPre, so it fires before syncoid streams anything; we can't
  #? hook syncoid's own estimate (Type=simple -> ExecStartPost fires before the
  #? send, ExecStopPost only after it), so replicate it: ask the NAS for its
  #? newest snapshot = the incremental base, then `zfs send -nP` a dry-run to
  #? size the raw stream (-w matches sendOptions); on a big push, notify-send
  #! `-`-prefixed in the unit, so any failure here never blocks the backup
  notifyLargeSend = pkgs.writeShellScript "syncoid-notify-large" ''
    set -euo pipefail

    dataset=${dataset}

    #? only meaningful inside a live graphical session
    bus="/run/user/$(${pkgs.coreutils}/bin/id --user)/bus"
    [ -S "$bus" ] || exit 0

    #? newest local snapshot = what this run will push up to (ascending + tail
    #? avoids the SIGPIPE that `sort --buffer-size | head` would trip under pipefail)
    newest=$(${zfs} list -H -d 1 -t snapshot -o name -s creation "$dataset" | ${tail} --lines=1)
    [ -n "$newest" ] || exit 0

    #? what the NAS already has -> the common base for the incremental
    nas=$(${timeout} 15 ${ssh} -o BatchMode=yes \
      ${remote} -- zfs list -H -p -d 1 -t snapshot -o name,guid ${target} \
      2>/dev/null || true)
    declare -A nas_guids=()
    while IFS=$'\t' read -r name guid; do
      [ -z "$name" ] || nas_guids[''${name#*@}]=$guid
    done <<< "$nas"
    #? same base as syncoid: the newest local snapshot with a matching name and guid on the
    #? NAS; the NAS's own newest may be pruned here already (an hourly after a day offline)
    common=""
    while IFS=$'\t' read -r name guid; do
      [ "''${nas_guids[''${name#*@}]:-}" != "$guid" ] || common=$name
    done < <(${zfs} list -H -p -d 1 -t snapshot -o name,guid -s creation "$dataset")
    #? no base (empty target / ssh hiccup): skip rather than mis-size a "full" send
    [ -n "$common" ] || exit 0
    #? already in sync -> nothing to send
    [ "$common" != "$newest" ] || exit 0

    #? dry-run the exact stream syncoid will push; `size <bytes>` is the estimate
    bytes=$(${zfs} send -n -P -w -I "$common" "$newest" 2>/dev/null \
      | ${lib.getExe pkgs.gawk} '/^size/ { print $2 }')
    [ -n "''${bytes:-}" ] || exit 0
    [ "$bytes" -ge ${toString largeSendThresholdBytes} ] || exit 0

    size=$(${pkgs.coreutils}/bin/numfmt --to=iec --suffix=B "$bytes")
    DBUS_SESSION_BUS_ADDRESS="unix:path=$bus" \
      ${notifySend} --app-name=Syncoid --urgency=normal \
      "Large ZFS backup to ${nasSshHost}" "${dataset}: ~$size, sending..."
  '';

  notifyFailure = pkgs.writeShellScript "syncoid-notify-failure" ''
    set -euo pipefail

    case "''${SERVICE_RESULT:-}" in
      (success|exec-condition|"") exit 0 ;;
    esac

    bus="/run/user/$UID/bus"
    [ -S "$bus" ] || exit 0

    DBUS_SESSION_BUS_ADDRESS="unix:path=$bus" \
      exec ${timeout} 5 ${notifySend} --app-name=Syncoid --urgency=critical \
      "ZFS backup to ${nasSshHost} failed" \
      "${dataset}: $SERVICE_RESULT (status: ''${EXIT_STATUS:-unknown}). See journalctl --unit=${unit}"
  '';
in
{
  services.syncoid = {
    enable = true;
    user = username;
    group = "users";
    # sshKey = "~/.ssh/id_ed25519";
    commonArgs = [
      "--no-sync-snap" # ? don't create own snapshots before syncing
      "--compress=none" # ? already compressed
    ];
    commands.${dataset} = {
      # TODO: hardcoded
      target = "${remote}:${target}";
      #? raw send: NAS stores encrypted blocks
      sendOptions = "w";
      extraArgs = [
        "--sshoption=StrictHostKeyChecking=accept-new"
      ];
    };
  };
  systemd.services."syncoid-zroot-persistent".serviceConfig = {
    ExecCondition = "${nasReachable}";
    #? upstream masks `+/run/syncoid/<unit>` (= RootDirectory) so it can't be
    #? re-mounted into itself inside ExecStart's chroot; but systemd resolves
    #? WorkingDirectory= relative to RootDirectory for ALL Exec* lines (incl.
    #? ExecCondition / `-+`-ExecStopPost), even when RootDirectoryStartOnly=true
    #? skips the actual chroot(); the mount-ns is still built, so any chdir
    #? lands on the masked path -> EACCES (no `+`) / ENOENT (with `+`, because
    #? the bind from StateDir isn't materialised yet at that stage); drop the
    #? mask: we have no other binds to re-target into the chroot root
    InaccessiblePaths = lib.mkForce [ ];
    #? need real ~/.ssh for `ssh -G`; ProtectHome=true mounts /home as noaccess;
    #? with tmpfs /home becomes empty, .ssh bind layers on top
    ProtectHome = lib.mkForce "tmpfs";
    #? ProtectHome=tmpfs also masks /run/user; re-expose it read-only so the
    #? notifier below can reach the session bus; /run/user always exists as a
    #? dir, so the bind never fails even with no session (notifier then skips)
    BindReadOnlyPaths = [ "/run/user" ];
    #? big-send notifier, BEFORE the push; `-` = ignore_errors so it never
    #? blocks the backup; merges with upstream's zfs-allow ExecStartPre and runs
    #? after it (unitOption list concat preserves definition order)
    ExecStartPre = [ "-${notifyLargeSend}" ];
    ExecStopPost = lib.mkBefore [
      "-${notifyFailure}"
    ];
  };

  environment.systemPackages = [ nasBackup ];
}
