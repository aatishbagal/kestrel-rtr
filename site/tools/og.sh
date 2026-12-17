#!/bin/bash
# Renders og.html to ../assets/og.png at 1200 x 630 with headless Chrome. Run after the hero picture changes.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
[ -x "$chrome" ] || { echo "Google Chrome not found; set CHROME to its binary" >&2; exit 1; }
"$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
  --virtual-time-budget=6000 --window-size=1200,630 \
  --screenshot="$here/../assets/og.png" "file://$here/og.html" >/dev/null 2>&1
sips -g pixelWidth -g pixelHeight "$here/../assets/og.png" | tail -2
