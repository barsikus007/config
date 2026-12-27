#!/usr/bin/env bash

type_colored_and_nix_truncate() {
  type_colored "$@" | nix_truncate
}

nix_truncate() {
  (
    # nix_store_regex='\(\/nix\/store\/[a-z0-9]\{32\}-\([^[:space:]]*\)\)'
    nix_store_regex='\(\/nix\/store\/[a-z0-9]\{32\}-\([^\/]*\)\)'
    underline=$(tput smul 2>/dev/null) || underline=''
    reset=$(tput sgr0 2>/dev/null) || reset=''
    osc8_start=$'\e]8;;file://'
    osc8_mid=$'\e\\\\'
    osc8_end=$'\e]8;;\e\\\\'
    # sed "s|${nix_store_regex}|${underline}\2${reset}|g"
    sed "s|${nix_store_regex}|${underline}${osc8_start}\1${osc8_mid}\2${osc8_end}${reset}|g"
  )
}

nix_shell_exec() {
  nix-shell --packages "$1" --run "$*"
}

nix_pkgs_only() {
  #? filter a `nix build --dry-run` plan down to real nixpkgs builds,
  #? hiding config glue (etc/hm/unit files, stylix assets, buildEnv) that never lands in the cache
  #? no reliable derivation flag marks glue, so this is a name whitelist: keep name-version, drop config-file extensions
  #? fast by default (uses eval-cache); on a dirty/uncommitted tree the plan may be STALE
  #? pass -f to force a fresh eval (slow, ~1-2 min), or just commit your changes first
  #? usage: nix_pkgs_only [-f] .#nixosConfigurations.ROG14.config.system.build.toplevel
  #? absolute path skips the nix-your-shell function: under --nom the plan never reaches the terminal
  #? the plan goes to stderr; anchoring on .drv keeps the build section, since fetched entries are out paths
  #? one package yields several drv (fhsenv/bwrap/init wrappers, same name under a different hash), so collapse by name
  local opts=()
  [[ ${1:-} == -f ]] && {
    opts=(--option eval-cache false); shift
  }
  /run/current-system/sw/bin/nix build --dry-run "${opts[@]}" "$@" 2>&1 |
    awk '
        BEGIN { RS = "[[:space:]]+" }
        !match($0, /\/nix\/store\/[a-z0-9]+-([^[:space:]]+)\.drv/, drv) { next }
        { $0 = drv[1] }
        !/-[0-9]/ { next }
        /\.(conf|json|png|css|xml|ini|sh|rules|pl|service|timer|pf2|theme|tar\.gz|tar\.xz|tar\.bz2|tar\.zst|zip)$/ { next }
        /-env$|initrd-linux|dbus-[0-9]|nixos-system-/ { next }
        /-(bwrap|init|extracted|vendor|fhsenv-rootfs|fhsenv-profile|modules-shrunk)$/ { next }
        { print }
      ' | sort --unique
}

nix_pkgs_only_host() {
  #? same, targeting the current host toplevel (or pass a hostname: nix_pkgs_only_host KBH)
  #? -f forwards the fresh-eval flag: nix_pkgs_only_host -f [hostname]
  local fresh=()
  [[ ${1:-} == -f ]] && {
    fresh=(-f); shift
  }
  nix_pkgs_only "${fresh[@]}" "${NH_FLAKE:-.}#nixosConfigurations.${1:-$HOST}.config.system.build.toplevel"
}

nix_copy_edit() {
  #? fd -H '\.lnk$'
  mv "$1" "$1.lnk"
  cp --no-preserve=mode,ownership "$1.lnk" "$1"
  nvim "$1"
}

nix_find_libs() {
  local lib
  ldd "$1" | awk '/not found/ {print $1}' | sort --unique | while read -r lib; do
    printf 'Lib: %s\n' "$lib"
    nix-locate "$lib" || return
    printf '\n'
  done
}

nix_build_time_fmt() {
  #? seconds -> "1h 7m 45s", dropping zero high units
  local s=$1
  ((s >= 3600)) && printf '%dh ' $((s / 3600))
  ((s >= 60)) && printf '%dm ' $((s % 3600 / 60))
  printf '%ds' $((s % 60))
}

nix_build_time_medians() {
  #? stdin: "<name> <secs>" lines -> "<median secs> <count> <name>" per name
  sort --key=1,1 --key=2,2n | awk '
    { if ($1 != cur && cur != "") flush(); cur = $1; a[++n] = $2 }
    END { if (cur != "") flush() }
    function flush(  k, m) {
      k = int((n + 1) / 2)
      m = (n % 2) ? a[k] : int((a[k] + a[k + 1]) / 2)
      print m, n, cur
      n = 0
    }'
}

nix_build_time_parse_date() {
  #? date string or shorthand (1w, 7d, 24h, 30m, 10s) -> UTC with fixed-width nanoseconds
  local val=$1
  case $val in
    (*[0-9]w) val="${val%w} weeks ago" ;;
    (*[0-9]d) val="${val%d} days ago" ;;
    (*[0-9]h) val="${val%h} hours ago" ;;
    (*[0-9]m) val="${val%m} minutes ago" ;;
    (*[0-9]s) val="${val%s} seconds ago" ;;
  esac
  date --utc --date="$val" '+%FT%T.%NZ' 2>/dev/null
}

nix_build_time_rows() {
  LC_ALL=C awk --field-separator=, --assign="since=$2" --assign="until=$3" --assign="prefix=${4:-}" '
    $4 ~ /^[0-9]+$/ && index($2, prefix) == 1 {
      fraction = substr($3, 21)
      sub(/Z$/, "", fraction)
      stamp = substr($3, 1, 19) "." substr(fraction "000000000", 1, 9) "Z"
      if ((since == "" || stamp >= since) && (until == "" || stamp <= until))
        print $1 "," $2 "," stamp "," $4
    }
  ' "$1"
}

nix_build_time_print_rows() {
  local name end secs
  while IFS=, read -r _ name end secs; do
    printf '%s\t%s\t%s\n' "$(date --date="$end" '+%F %T')" "$(nix_build_time_fmt "$secs")" "$name"
  done
}

nix_build_time() {
  #? build durations recorded by rom: ~/.local/state/rom/build-reports-v1.csv
  #? rom keeps the last ten successful builds per versioned drv name and host, not per drv hash
  #? matches drv names by prefix and reports medians across the selected rows
  #? usage: nix_build_time [--since <time>] [--until <time>] <name>...
  #?        nix_build_time [--since <time>] [--until <time>] --top [N]   (default 10)
  #?        nix_build_time --since <time> [--until <time>]
  local csv=${XDG_STATE_HOME:-$HOME/.local/state}/rom/build-reports-v1.csv
  local since_utc="" until_utc="" top="" bound arg rows name med count
  local packages=()
  while [[ $# -gt 0 ]]; do
    case $1 in
      (--since | --until)
        if [[ -z ${2:-} ]] || ! bound=$(nix_build_time_parse_date "$2"); then
          printf 'nix_build_time: invalid %s date: %s\n' "$1" "${2:-}" >&2
          return 1
        fi
        if [[ $1 == --since ]]; then
          since_utc=$bound
        else
          until_utc=$bound
        fi
        shift 2
        ;;
      (--top)
        if [[ -n ${2:-} && $2 =~ ^[0-9]+$ ]]; then
          top=$2
          shift 2
        else
          top=10
          shift
        fi
        ;;
      (--)
        shift
        packages+=("$@")
        break
        ;;
      (-*)
        printf 'nix_build_time: unknown option: %s\n' "$1" >&2
        return 1
        ;;
      (*)
        packages+=("$1")
        shift
        ;;
    esac
  done
  if [[ -z $top && -z $since_utc && -z $until_utc ]] && ((${#packages[@]} == 0)); then
    printf 'usage: nix_build_time [--since <time>] [--until <time>] [<name>... | --top [N]]\n' >&2
    return 1
  fi
  if [[ ! -r $csv ]]; then
    printf '%s: cannot read rom build history\n' "$csv" >&2
    return 1
  fi
  if [[ -n $top ]]; then
    nix_build_time_rows "$csv" "$since_utc" "$until_utc" |
      awk --field-separator=, '{print $2, $4}' |
      nix_build_time_medians |
      sort --key=1,1nr --key=3,3 |
      awk --assign="limit=$top" 'NR <= limit' |
      while read -r med count name; do
        printf '%s\t%s (%d build%s)\n' "$(nix_build_time_fmt "$med")" "$name" "$count" "$([[ $count -gt 1 ]] && printf s)"
      done
    return
  fi
  if ((${#packages[@]} == 0)); then
    nix_build_time_rows "$csv" "$since_utc" "$until_utc" |
      sort --field-separator=, --key=3,3 |
      nix_build_time_print_rows
    return
  fi
  for arg in "${packages[@]}"; do
    rows=$(nix_build_time_rows "$csv" "$since_utc" "$until_utc" "$arg") || return 1
    if [[ -z $rows ]]; then
      printf '%s: no matching builds recorded by rom\n' "$arg" >&2
      continue
    fi
    printf '%s\n' "$rows" | sort --field-separator=, --key=2,2 --key=3,3 | nix_build_time_print_rows
    printf '%s\n' "$rows" | awk --field-separator=, '{print $2, $4}' | nix_build_time_medians | while read -r med count name; do
      printf '∅ %s: %s (%d build%s)\n' "$name" "$(nix_build_time_fmt "$med")" "$count" "$([[ $count -gt 1 ]] && printf s)"
    done
  done
}

INFRA_FLAKE="$HOME/Projects/infra"
nnn() {
  local flake=${NH_OS_FLAKE:-${NH_FLAKE:-$HOME/config/nix}}
  local prefetched snapshot

  if sudo true &&
    prefetched=$(command nix flake prefetch --json "$flake") &&
    snapshot=$(jq --raw-output --exit-status '
      "path:\(.storePath)" + (if .locked.dir then "?dir=" + (.locked.dir | @uri) else "" end)
    ' <<<"$prefetched") &&
    nh os switch "$snapshot" --keep-going --no-write-lock-file "$@"; then
    notify-send 'System build success' && exec "$SHELL"
  fi

  notify-send 'System build failed'
  return 1
}
nn_router() {
  nix shell "$INFRA_FLAKE"#dewclaw-env --update-input public --command deploy-xiaomi_ax3600 --reload
}
nn_remote() {
  local hostname=$1
  shift
  nh os switch "$INFRA_FLAKE" --update-input public --hostname="$hostname" --target-host="$hostname" "$@"
}
nnas() {
  nn_remote NAS --build-host=NAS --elevation-strategy=passwordless "$@"
}
deploy_remote() {
  (
    local -a deploy_args=()
    while (($#)); do
      case "$1" in
        (--)
          shift; break
          ;;
        (*)
          deploy_args+=("$1"); shift
          ;;
      esac
    done

    cd "$INFRA_FLAKE" || exit 1
    nix flake update public || exit 1
    deploy --skip-checks "${deploy_args[@]}" -- \
      --max-jobs 16 --log-format internal-json "$@" 2>&1 | rom
  )
}
unlock_remote() {
  local host="${1:?usage: unlock_remote <host>}"
  sops --decrypt --extract '["disk_key"]' "$INFRA_FLAKE/secrets/bootstrap/${host}.yaml" | ssh -p 22220 -t -o ConnectTimeout=3 -o ConnectionAttempts=30 "root@$host"
}

nix_home_manager_build_and_activate() {
  local NIX_EVAL="${NH_FLAKE:-$HOME/config/nix}#nixosConfigurations.$HOST.config.home-manager.users.$USER.home.activationPackage"
  local OUT
  echo "building $NIX_EVAL..."
  OUT=$(nix build --option substitute false --no-link --print-out-paths "$NIX_EVAL") || return
  echo "built $OUT"
  #? mirror _nn: pick specialisation from darkman theme
  local ACTIVATE="$OUT/activate"
  if [ -f ~/.cache/darkman/mode.txt ]; then
    echo "Current theme is: $(cat ~/.cache/darkman/mode.txt)"
    case "$(cat ~/.cache/darkman/mode.txt)" in
      ("light") ACTIVATE="$OUT/specialisation/light/activate" ;;
    esac
  else
    echo "No theme file found"
  fi
  "$ACTIVATE"
}

nix_build_and_link() {
  local NIX_REPL=$1

  local NIX_FILE=$2
  local NIX_EVAL=$3
  local CONFIG_LOCATION=$4
  local CALLBACK=${5:-}

  nix-instantiate --parse "$NIX_FILE" >/dev/null || return
  echo "$NIX_FILE syntax correct"
  echo "eval $NIX_EVAL and build..."
  nix build --file "$NIX_REPL" "$NIX_EVAL" --out-link "$CONFIG_LOCATION" --option substitute false || return
  [[ -n $CALLBACK ]] || return 0
  echo "Done, exec callback..."
  bash -c "$CALLBACK"
}

nix_home_manager_build_and_link() {
  # TODO: use dix to determine is config changed/changed paths and link
  local NIX_REPL=$1
  local NIX_FILE=$2
  local CALLBACK=$3
  local NIX_EVAL=home.home.activationPackage OUT

  nix-instantiate --parse "$NIX_FILE" >/dev/null || return
  echo "$NIX_FILE syntax correct"
  echo "eval $NIX_EVAL and build..."
  OUT=$(nix build --file "$NIX_REPL" "$NIX_EVAL" --option substitute false --print-out-paths) || return
  echo "built $OUT"
  sh "$OUT"/bin/home-manager-generation || return
  echo "Done, exec callback..."
  bash -c "$CALLBACK"
}

nix_hot_reload() {
  local NIX_FILE=$2
  echo "watching with inotifywait: $NIX_FILE"

  while inotifywait --quiet --event close_write,move,create,delete "$(dirname "$NIX_FILE")" >/dev/null 2>&1; do
    # простой дебаунс
    # если WATCH_PATH файл, то убедимся что он тронут
    [[ -e $NIX_FILE ]] || continue
    if ! nix_build_and_link "$@"; then
      echo "build failed; waiting for next change..."
    fi
  done
}

nix_home_manager_reload() {
  nix_home_manager_build_and_link "$HOME/config/nix/repl.nix" "$HOME/config/nix/home" \
    'systemctl --user restart noctalia'
}

nix_hot_reload_noctalia() {
  nix_hot_reload "$HOME/config/nix/repl.nix" "$HOME/config/nix/home/desktop/manager/noctalia-niri.nix" \
    'home.xdg.configFile."noctalia/settings.json"' "$HOME/.config/noctalia/settings.json" \
    'systemctl --user restart noctalia'
}

nix_hot_reload_niri() {
  nix_hot_reload "$HOME/config/nix/repl.nix" "$HOME/config/nix/home/desktop/manager/niri.nix" \
    'home.xdg.configFile."niri/config.kdl"' "$HOME/.config/niri/config.kdl"
}

nix_open_package() {
  yazi "$(nix build --no-link --print-out-paths nixpkgs#"$1")"
}

nix_ssh_mount() {
  #? mount remote host filesystem locally via sshfs and open subshell
  #? usage: nix_ssh_mount <[user@]host> [remote_path]
  local target=${1:?usage: nix_ssh_mount <[user@]host> [remote_path]}
  local rpath=${2:-/}
  local host=${target##*@}
  local mnt="/tmp/sshfs-$host"
  local rc=0
  mkdir --parents "$mnt" || return
  if sshfs -o auto_unmount,compression=yes,kernel_cache "$target:$rpath" "$mnt"; then
    (cd "$mnt" && "$SHELL") || rc=$?
    fusermount3 -u "$mnt" 2>/dev/null || true
  else
    rc=$?
  fi
  rmdir "$mnt" 2>/dev/null || true
  return "$rc"
}

nix_ssh_env() {
  #? push nix-toolkit to remote nix store and open its shell there
  #? usage: nix_ssh_env <[user@]host> [ssh_opts...]
  local target=${1:?usage: nix_ssh_env <[user@]host> [ssh_opts...]}
  shift
  local toolkit
  toolkit=$(nix build --no-link --print-out-paths "${NH_FLAKE:-$HOME/config/nix}#nix-toolkit") || return 1
  NIX_SSHOPTS="$*" nix copy --no-check-sigs --substitute-on-destination --to "ssh-ng://$target" "$toolkit" || return 1
  #? own session name: a session started by the host's zellij would lack the toolkit env
  ssh -t "$target" "$@" "$toolkit/bin/nix-toolkit $(_zellij_remote_cmd "${target##*@}-toolkit") || $toolkit/bin/nix-toolkit"
}

alias nsm=nix_ssh_mount
alias nse=nix_ssh_env
