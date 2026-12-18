#!/bin/bash
# Takes the website's iPhone pictures from the app in demo mode and puts them in site/assets/screens.
#
#   site/tools/screenshots/capture.sh            capture, pick the first frame in range, update the site
#   PICK_DASHBOARD=04 PICK_RIDE=02 site/tools/screenshots/capture.sh --reuse
#                                                use frames from the last run, picking other ones
#   site/tools/screenshots/capture.sh --draft    capture without the Panchang font, into the work folder only
#
# Needs Xcode, Google Chrome (for the social image) and cwebp (Homebrew's webp package).
# The simulator "Kestrel Screenshots" (iPhone 17 Pro Max, newest iOS) is created if missing and erased first,
# then set to British English, dark mode, Reduce Motion and a clean status bar.
set -euo pipefail
repo="$(cd "$(dirname "$0")/../../.." && pwd)"
site="$repo/site"
work="${KESTREL_SCREENS_WORK:-${TMPDIR:-/tmp}/kestrel-site-screens}"
device_name="Kestrel Screenshots"
device_type="com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max"
draft=0; reuse=0
for arg in "$@"; do
  case "$arg" in
    --draft) draft=1 ;;
    --reuse) reuse=1 ;;
    *) echo "unknown option $arg" >&2; exit 2 ;;
  esac
done

if [ $draft = 0 ] && [ ! -f "$repo/Kestrel/Fonts/Panchang-Semibold.otf" ]; then
  echo "Kestrel/Fonts/Panchang-Semibold.otf is missing: without it the app falls back to SF Pro Expanded and the" >&2
  echo "pictures would not match the brand. Download Panchang from Fontshare first (see README, Fonts)." >&2
  exit 1
fi
command -v cwebp >/dev/null || { echo "cwebp not found: brew install webp" >&2; exit 1; }

frames="$work/frames"
if [ $reuse = 0 ]; then
  runtime="$(xcrun simctl list runtimes available | grep -oE 'com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9-]+$' | tail -1)"
  udid="$(xcrun simctl list devices available | grep -F "$device_name (" | grep -oE '[0-9A-F-]{36}' | head -1 || true)"
  if [ -z "$udid" ]; then
    udid="$(xcrun simctl create "$device_name" "$device_type" "$runtime")"
  fi
  echo "Simulator $device_name $udid"
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
  xcrun simctl erase "$udid"
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  # A freshly erased simulator resets its settings once after its first boot, so they are written after it and
  # take effect on the second. British English gives the 24-hour clock the app also shows; Reduce Motion stops the
  # landscape dashboard's numbers from blurring while they change.
  sleep 10
  xcrun simctl spawn "$udid" defaults write -g AppleLocale en_GB
  xcrun simctl spawn "$udid" defaults write -g AppleLanguages -array en-GB
  xcrun simctl spawn "$udid" defaults write com.apple.Accessibility ReduceMotionEnabled -bool YES
  xcrun simctl shutdown "$udid"
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  sleep 3
  [ "$(xcrun simctl spawn "$udid" defaults read com.apple.Accessibility ReduceMotionEnabled)" = 1 ] \
    && [ "$(xcrun simctl spawn "$udid" defaults read -g AppleLocale)" = en_GB ] \
    || { echo "The simulator did not keep Reduce Motion or the en_GB locale" >&2; exit 1; }
  xcrun simctl ui "$udid" appearance dark
  # The clock stays live, so it agrees with the times the app shows.
  status_bar() {
    xcrun simctl status_bar "$udid" override --dataNetwork wifi --wifiMode active --wifiBars 3 \
      --cellularMode active --cellularBars 4 --operatorName "" --batteryState discharging --batteryLevel 100
  }
  # Just after booting the simulator can refuse the override once.
  status_bar || { sleep 5; status_bar; }

  rm -rf "$frames"; mkdir -p "$frames"
  run_test() {
    TEST_RUNNER_SCREENSHOT_DIR="$frames" xcodebuild test \
      -workspace "$repo/Kestrel.xcworkspace" -scheme KestrelScreenshots \
      -destination "id=$udid" -derivedDataPath "$work/DerivedData" -only-testing:"KestrelScreenshots/$1" \
      -resultBundlePath "$work/result-$1-$(date +%Y%m%d-%H%M%S).xcresult" -quiet
  }
  run_test SiteScreenshots

  # Demo mode feeds no widgets, so the widgets' snapshot file gets invented demo values here.
  info="$work/DerivedData/Build/Products/Debug-iphonesimulator/Kestrel.app/Info.plist"
  group="$(xcrun simctl get_app_container "$udid" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$info")" \
    "$(/usr/libexec/PlistBuddy -c 'Print :KestrelAppGroup' "$info")")"
  mkdir -p "$group/Widgets"
  python3 -I "$site/tools/screenshots/widget-snapshot.py" > "$group/Widgets/snapshot.json"
  run_test WidgetScreenshots
fi

echo
cat "$frames/dashboard.log" "$frames/ride.log" 2>/dev/null || true
# A page of every frame, to choose sharp ones: the portrait RPM tile blurs while it changes.
{
  echo '<!DOCTYPE html><title>Frames</title><body style="background:#222;color:#ccc;font:13px sans-serif">'
  for f in "$frames"/dashboard-*.png "$frames"/ride-*.png; do
    [ -f "$f" ] && echo "<figure style=\"display:inline-block;margin:6px\"><img src=\"$(basename "$f")\" height=\"420\"><figcaption>$(basename "$f" .png)</figcaption></figure>"
  done
} > "$frames/index.html"
echo "Frames to choose from: $frames/index.html"
[ $draft = 1 ] && { echo; echo "Draft frames in $frames (site not changed)"; exit 0; }

pick() { local name="$1" chosen="$2"; [ -n "$chosen" ] && echo "$frames/$name-$chosen.png" || head -1 "$frames/$name.log" | awk -v d="$frames" '{print d "/" $1 ".png"}'; }
out="$site/assets/screens"
dash="$(pick dashboard "${PICK_DASHBOARD:-}")"
ride="$(pick ride "${PICK_RIDE:-}")"
echo
echo "Hero:     $(basename "$dash")"
echo "Ride:     $(basename "$ride")"

# Pictures are kept at twice their size on the page: 956 x 440, 300 x 652 and 300 wide for the Garage card.
sips -z 880 1912 "$dash" --out "$out/dashboard.png" >/dev/null
sips -z 1304 600 "$ride" --out "$out/ride.png" >/dev/null
read -r gx gy gw gh < "$frames/garage.crop"
sips -c "$gh" "$gw" --cropOffset "$gy" "$gx" "$frames/garage.png" --out "$work/garage-crop.png" >/dev/null
sips --resampleWidth 600 "$work/garage-crop.png" --out "$out/garage.png" >/dev/null
echo "Garage:   $(sips -g pixelWidth -g pixelHeight "$out/garage.png" | awk '/pixel/{printf "%s ", $2}')"
# The widgets at twice their size on the page: 170 and 364 wide.
for pair in widget-small:340 widget-medium:728; do
  name="${pair%%:*}"
  read -r x y w h < "$frames/$name.crop"
  sips -c "$h" "$w" --cropOffset "$y" "$x" "$frames/$name.png" --out "$work/$name-crop.png" >/dev/null
  sips --resampleWidth "${pair##*:}" "$work/$name-crop.png" --out "$out/$name.png" >/dev/null
done

python3 -I "$site/tools/screenshots/strip-metadata.py" "$out"/dashboard.png "$out"/ride.png "$out"/garage.png "$out"/widget-*.png
for f in dashboard ride garage widget-small widget-medium; do
  cwebp -quiet -q 90 -m 6 "$out/$f.png" -o "$out/$f.webp"
done
"$site/tools/og.sh" >/dev/null
"$site/tools/check.sh" --fix
