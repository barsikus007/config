#!/usr/bin/env bash
#? push a built system to cachix, leaving out paths from third-party caches
#? usage: cachix-push.sh [system path | failed system .drv] [host]   (defaults: /run/current-system, hostname)
set -euo pipefail

command -v cachix >/dev/null || exec nix shell nixpkgs#cachix --command "$0" "$@"

out=$(readlink --canonicalize "${1:-/run/current-system}")
host="${2:-$(hostname)}"
cache="${CACHIX_CACHE:-barsikus007}"

tmp_dir=$(mktemp --directory)
trap 'rm --recursive --force "$tmp_dir"' EXIT
cd "$tmp_dir"

if [[ $out == *.drv ]]; then
  #? the system output is missing; only local builds have just the ultimate flag, without a content address or cache signature
  nix-store --query --requisites --include-outputs "$out" | nix path-info --stdin --sigs >paths
  awk 'NF == 2 && $2 == "ultimate" { print $1 }' paths | sort >candidates
else
  nix path-info --recursive --sigs "$out" >paths
  awk '{ print $1 }' paths | sort >candidates
fi

#? cachix pushes whole closures and skips only cache.nixos.org, so paths signed by other caches
#? (lantian, nix-community, ...) stay out together with everything that references them
awk -v own="$cache.cachix.org-1" '
  { t = 0
    for (i = 2; i <= NF; i++) {
      n = $i; sub(/:.*/, "", n)
      if (n == "cache.nixos.org-1" || n == own) next
      if (n != "ca" && n != "ultimate") t = 1
    }
    if (t) print $1 }' <paths | sort >third
if [ -s third ]; then xargs nix-store --query --referrers-closure <third | sort --unique; fi >skip
comm -2 -3 candidates skip >filtered
if [ -s filtered ]; then cachix push "$cache" <filtered; fi

[[ $out != *.drv ]] || exit 0

#? marker for the "already built" probe in .github/workflows/ci.yml
printf '%s' "$out" >marker
nix store add --name "ci-$host" marker | cachix push "$cache"
