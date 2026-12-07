#!/usr/bin/env bash
#? push a built system to cachix, leaving out paths from third-party caches
#? usage: cachix-push.sh [system path] [host]   (defaults: /run/current-system, hostname)
set -euo pipefail

command -v cachix >/dev/null || exec nix shell nixpkgs#cachix --command "$0" "$@"

out=$(readlink --canonicalize "${1:-/run/current-system}")
host="${2:-$(hostname)}"
cache="${CACHIX_CACHE:-barsikus007}"

tmp_dir=$(mktemp --directory)
trap 'rm --recursive --force "$tmp_dir"' EXIT
cd "$tmp_dir"

#? cachix pushes whole closures and skips only cache.nixos.org, so paths signed by other caches
#? (lantian, nix-community, …) stay out together with everything that references them
nix path-info --recursive "$out" | sort >candidates
xargs nix path-info --sigs <candidates | awk -v own="$cache.cachix.org-1" '
  { t = 0
    for (i = 2; i <= NF; i++) {
      n = $i; sub(/:.*/, "", n)
      if (n == "cache.nixos.org-1" || n == own) next
      if (n != "ca" && n != "ultimate") t = 1
    }
    if (t) print $1 }' | sort >third
if [ -s third ]; then xargs nix-store --query --referrers-closure <third | sort --unique; fi >skip
comm -23 candidates skip | cachix push "$cache"

#? marker for the "already built" probe in .github/workflows/ci.yml
printf '%s' "$out" >marker
nix store add --name "ci-$host" marker | cachix push "$cache"
