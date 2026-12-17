#!/bin/bash
# Renders the drawn screens from drawn.html to PNG with headless Chrome, at twice their size in points.
# Usage: drawn.sh OUTPUT_DIR [screen ...]   Screens: dashboard ride watch-nav watch-bike garage
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="${1:?output folder}"; shift
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
[ -x "$chrome" ] || { echo "Google Chrome not found; set CHROME to its binary" >&2; exit 1; }
size() {
  case "$1" in
    dashboard) echo 956,440 ;;
    ride) echo 300,620 ;;
    watch-nav|watch-bike) echo 208,248 ;;
    garage) echo 300,352 ;;
    *) echo "unknown screen $1" >&2; exit 1 ;;
  esac
}
mkdir -p "$out"
screens=("$@"); [ ${#screens[@]} -gt 0 ] || screens=(dashboard ride watch-nav watch-bike garage)
for s in "${screens[@]}"; do
  "$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 \
    --virtual-time-budget=6000 --window-size="$(size "$s")" \
    --screenshot="$out/$s.png" "file://$here/drawn.html?s=$s" >/dev/null 2>&1
  echo "$out/$s.png"
done
