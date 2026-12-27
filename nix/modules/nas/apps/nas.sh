#!/usr/bin/env bash
set -o errexit -o nounset -o pipefail

registry=/etc/nas/apps.json

usage() {
  printf 'usage: nas | nas logs <app> [--follow | --lines=N] | nas sh <app> | nas restart <app>\n' >&2
  exit 2
}

if (($# == 0)) && [[ -t 0 && -t 1 ]]; then
  printf -v nas '%q' "$0"
  admin=$nas
  if ((EUID != 0)); then
    admin="sudo $nas"
  fi
  restart="
    printf 'restart %s? [y/N] ' {1}
    read -r answer && [[ \$answer == [yY] ]] && $admin restart {1}
  "
  "$0" | fzf --with-shell="$BASH -c" --layout=reverse --prompt='nas> ' \
    --header-lines=1 --track --id-nth=1 \
    --header='enter: logs | alt-s: shell | alt-r: restart | ctrl-r: refresh' \
    --preview="$nas logs {1} --lines=20" --preview-window=down,40%,wrap,follow \
    --bind="enter:execute($nas logs {1} --follow)+refresh-preview" \
    --bind="alt-s:execute($admin sh {1})+refresh-preview" \
    --bind="alt-r:execute($restart)+reload-sync($nas)" \
    --bind="ctrl-r:reload-sync($nas)+refresh-preview" || [[ $? == 130 ]]
  exit
fi

if (($# == 0)); then
  mapfile -t units < <(jq --raw-output '.[].units[]' "$registry")
  #? systemctl separates the results with blank lines, in argument order
  systemctl show --property=ActiveState --value -- "${units[@]/%/.service}" |
    jq --raw-input --slurp --raw-output --slurpfile registry "$registry" '
      [splits("\n") | select(length > 0)] as $states |
      $registry[0] |
      [[.[] | .units[]], $states] | transpose | map({key: .[0], value: .[1]}) | from_entries as $status |
      ["NAME", "ZONE", "ADDRESS", "RUNTIME", "STATE", "URL"],
      ($registry[0] | to_entries[] | .key as $name | .value |
        [.units[] | select($status[.] != "active") | "\(.):\($status[.] // "unknown")"] as $bad |
        [$name, .zone, .address, .runtime, (if $bad == [] then "active" else $bad | join(",") end), .url // "-"])
      | @tsv' | column --table --separator $'\t'
  exit
fi

(($# >= 2)) || usage
command=$1
name=$2
shift 2
app=$(jq --compact-output --exit-status --arg name "$name" '.[$name]' "$registry") || {
  printf 'unknown app: %s\n' "$name" >&2
  exit 1
}

case "$command" in
  (logs)
    if (($# == 1)) && [[ $1 == -f || $1 == --follow ]]; then
      set -- --follow
    elif (($# == 1)) && [[ $1 =~ ^--lines=[0-9]+$ ]]; then
      set -- "$1" --no-pager
    elif (($#)); then
      usage
    fi
    exec journalctl "$@" "_SYSTEMD_SLICE=$(jq --raw-output .slice <<<"$app")"
    ;;
  (restart)
    (($# == 0)) || usage
    mapfile -t units < <(jq --raw-output '.units[]' <<<"$app")
    exec systemctl restart -- "${units[@]/%/.service}"
    ;;
  (sh)
    (($# == 0)) || usage
    case $(jq --raw-output .runtime <<<"$app") in
      (podman) exec podman exec --interactive --tty "$name" sh ;;
      (nspawn) exec machinectl shell "$name" ;;
      (native)
        shell=(runuser --user "$(jq --raw-output .user <<<"$app")" -- /bin/sh)
        if [[ $(jq --raw-output .zone <<<"$app") == host ]]; then
          exec "${shell[@]}"
        fi
        exec nsenter --net="/run/netns/$name" -- "${shell[@]}"
        ;;
    esac
    ;;
  (*) usage ;;
esac
