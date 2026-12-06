#!/usr/bin/env bash
# Build the browser entry package (src/web) for the js target.
# Legacy moon.mod.json / moon.pkg.json manifests in .mooncakes are migrated the
# same way as scripts/moon_build_native.sh, since moonc 0.10 rejects them.
#
# Usage:
#   scripts/moon_build_web.sh            # release build
#   scripts/moon_build_web.sh --debug    # debug build
# Output: _build/js/<release|debug>/build/src/web/web.js (ES module, exports `calc`)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

MODE=(--release)
if [ "${1:-}" = "--debug" ]; then
  MODE=()
elif [ -n "${1:-}" ]; then
  echo "usage: $0 [--debug]" >&2
  exit 1
fi

list_legacy_manifests() {
  if [ ! -d .mooncakes ]; then
    return 0
  fi
  find .mooncakes \( -name moon.mod.json -o -name moon.pkg.json \) | sort
}

migrate_legacy_manifests() {
  local json dir dest
  while IFS= read -r json; do
    [ -n "$json" ] || continue
    dir="$(dirname "$json")"
    case "$json" in
      */moon.mod.json) dest="$dir/moon.mod" ;;
      */moon.pkg.json) dest="$dir/moon.pkg" ;;
      *) continue ;;
    esac
    if [ ! -f "$dest" ]; then
      moon tool migrate-manifest --old "$json" --dest "$dest"
    fi
    rm -f "$json"
  done < <(list_legacy_manifests)
}

for round in 1 2 3 4 5 6 7 8 9 10; do
  migrate_legacy_manifests
  if moon build --target js ${MODE[@]+"${MODE[@]}"} src/web; then
    exit 0
  fi
  if [ -z "$(list_legacy_manifests)" ]; then
    echo "moon_build_web: build failed and no legacy manifests remain" >&2
    exit 1
  fi
  echo "moon_build_web: retrying after manifest migration (round $round)"
done

echo "moon_build_web: gave up after 10 rounds" >&2
exit 1
