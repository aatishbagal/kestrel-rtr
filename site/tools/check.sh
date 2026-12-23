#!/bin/bash
# Checks the site before it is committed. Needs only what macOS ships with.
# Usage: site/tools/check.sh          check, exit 1 on any failure
#        site/tools/check.sh --fix    first update the CSP script hash in _headers and the ?v= stamps on assets
set -u
site="$(cd "$(dirname "$0")/.." && pwd)"
cd "$site" || exit 1
fix=0; [ "${1:-}" = "--fix" ] && fix=1
fails=0
fail() { echo "FAIL  $*"; fails=$((fails + 1)); }
ok() { echo "ok    $*"; }
pages="index.html privacy.html 404.html"

script_hash() {
  { printf '\n'; sed -n '/^<script>$/,/^<\/script>$/{/^<script>$/d;/^<\/script>$/d;p;}' "$1"; } | openssl dgst -sha256 -binary | openssl base64
}
stamp() { shasum -a 256 "$1" | cut -c1-8; }

if [ $fix = 1 ]; then
  h="$(script_hash index.html)"
  sed -i '' -E "s#script-src 'sha256-[^']*'#script-src 'sha256-$h'#" _headers
  for p in $pages; do
    for ref in $(grep -oE '"/?assets/[^"?]+(\?v=[0-9a-f]*)?"' "$p" | tr -d '"' | sort -u); do
      file="${ref%%\?*}"; file="${file#/}"
      [ -f "$file" ] || continue
      new="${ref%%\?*}?v=$(stamp "$file")"
      [ "$ref" = "$new" ] || sed -i '' "s#\"$ref\"#\"$new\"#g" "$p"
    done
  done
  echo "fixed  CSP hash and asset stamps"
fi

for f in index.html privacy.html 404.html site.css robots.txt sitemap.xml _headers; do
  [ -f "$f" ] || fail "missing $f"
done

# Claims the spec forbids. The page may name TVS only to say it is not affiliated.
grep -niE 'app ?store|download on the' index.html && fail "mentions the App Store"
grep -niE 'turn[- ](by[- ]turn|cues?|arrows?|directions?)[^.<]{0,40}(cluster|dash)' index.html && fail "claims turn cues on the cluster"
grep -niE 'RTR ?(180|310)|Apache RR|Ronin|Raider|Jupiter|NTorq|iQube|other (bikes|models|motorcycles)|(any|all|every|most) (TVS|bikes?|motorcycles?)' index.html && fail "claims other bikes"
if sed 's/<[^>]*>/ /g' index.html | tr '.' '\n' | grep -iE '\b(affiliated|endorsed|official|partner(ed|ship)?|sponsored|approved|certified|authori[sz]ed)\b' | grep -viE '\b(not|unofficial)\b'; then
  fail "affiliation wording that is not a denial"
fi
grep -q 'not affiliated with, endorsed by, or connected to TVS Motor Company' index.html || fail "footer disclaimer missing"
grep -q 'not affiliated with TVS Motor Company' index.html || fail "hero note missing"
grep -q 'href="/privacy"' index.html || fail "footer link to the privacy policy missing"
grep -qE 'Last updated [0-9]{1,2} [A-Z][a-z]+ 20[0-9]{2}' privacy.html || fail "privacy.html: date missing"

# No TVS logo or brand artwork.
find assets -iname '*tvs*' -o -iname '*apache*' -o -iname '*smartxonnect*' -o -iname '*logo*' | grep . && fail "brand artwork in assets"
grep -niE '(src|srcset|href)="[^"]*(tvs|apache|smartxonnect)[^"]*\.(png|jpe?g|webp|svg|gif)' index.html && fail "brand artwork referenced"

# No metadata in pictures: no EXIF, XMP or text chunks, which can hold a place, a device or a name.
for f in assets/*.png assets/screens/*.png; do
  grep -qaE 'eXIf|iTXt|tEXt|zTXt|Exif' "$f" && fail "$f: metadata: run tools/screenshots/strip-metadata.py on it"
done
grep -qaE 'EXIF|XMP ' assets/screens/*.webp && fail "a WebP picture holds metadata"

# Outside requests: only the Fontshare stylesheet. Plain links (<a>, canonical, og:) are not requests.
for p in $pages; do
  grep -niE '<script[^>]+src=' "$p" && fail "$p: script src"
  grep -niE '<(iframe|object|embed|form)\b' "$p" && fail "$p: iframe, object, embed or form"
  grep -niE 'googletagmanager|google-analytics|gtag\(|plausible|umami|fathom|cloudflareinsights|beacon\.min|segment\.(io|com)|mixpanel|hotjar|clarity\.ms|matomo|posthog|sentry' "$p" && fail "$p: analytics snippet"
  grep -noE '(src|srcset)="(https?:)?//[^"]*"' "$p" && fail "$p: outside image or script"
  grep -oE '<link [^>]*>' "$p" | grep -vE 'rel="canonical"' | grep -oE 'href="(https?:)?//[^"]*"' | grep -v '^href="https://api.fontshare.com/v2/css?f\[\]=panchang@600&display=swap"$' | grep . && fail "$p: outside <link>"
done
grep -nE 'url\((["'\'']?)(https?:)?//' site.css && fail "site.css: outside url()"
grep -nE '@import' site.css && fail "site.css: @import"

# Links, alt text and image sizes.
for p in $pages; do
  grep -nE '<a\b' "$p" | grep -vE '<a\b[^>]*\bhref="[^"]+"' && fail "$p: link without href"
  grep -nE '<a\b[^>]*>[[:space:]]*</a>' "$p" && fail "$p: link without text"
  grep -oE '<img\b[^>]*>' "$p" | grep -vE '\balt="' && fail "$p: img without alt"
  grep -oE '<img\b[^>]*>' "$p" | grep -vE '\bwidth="[0-9]+"[^>]*\bheight="[0-9]+"|\bheight="[0-9]+"[^>]*\bwidth="[0-9]+"' && fail "$p: img without width and height"
done
for p in $pages; do [ "$(grep -c '<h1\b' "$p")" = 1 ] || fail "$p must have exactly one h1"; done

# Settings object and the TestFlight fallback.
grep -qE "^  testflight: '[^']*'," index.html || fail "SITE.testflight missing"
grep -q 'TestFlight link coming soon' index.html || fail "TestFlight fallback text missing"

# CSP hash and asset stamps.
h="$(script_hash index.html)"
grep -q "script-src 'sha256-$h'" _headers || fail "CSP script hash is stale: run check.sh --fix"
for p in $pages; do
  for ref in $(grep -oE '"/?assets/[^"]+"' "$p" | tr -d '"' | sort -u); do
    file="${ref%%\?*}"; file="${file#/}"
    if [ ! -f "$file" ]; then fail "$p: missing $file"; continue; fi
    [ "$ref" = "${ref%%\?*}?v=$(stamp "$file")" ] || fail "$p: stale stamp on $file: run check.sh --fix"
  done
done

# Each picture is stored at twice the size the page gives it.
for p in $pages; do
  grep -oE '<img\b[^>]*>' "$p" | while read -r tag; do
    file="$(printf '%s' "$tag" | sed -nE 's/.*src="\/?(assets\/screens\/[^"?]+\.png)[?"].*/\1/p')"
    [ -n "$file" ] && [ -f "$file" ] || continue
    w="$(printf '%s' "$tag" | sed -nE 's/.*width="([0-9]+)".*/\1/p')"; h="$(printf '%s' "$tag" | sed -nE 's/.*height="([0-9]+)".*/\1/p')"
    pw="$(sips -g pixelWidth "$file" | awk '/pixelWidth/{print $2}')"; ph="$(sips -g pixelHeight "$file" | awk '/pixelHeight/{print $2}')"
    [ "$((w * 2))" = "$pw" ] && [ "$((h * 2))" = "$ph" ] || echo "FAIL  $p: $file is $pw x $ph: give it width=\"$((pw / 2))\" height=\"$((ph / 2))\""
  done
done | tee /dev/stderr | grep -q FAIL 2>/dev/null && fail "picture sizes do not match their width and height"

# Image sizes and page weight. Over 300 KB is a warning.
echo
echo "Images"
total_png=0; total_webp=0
for f in $(find assets -type f \( -name '*.png' -o -name '*.webp' -o -name '*.svg' \) | sort); do
  b=$(stat -f %z "$f")
  w=""; [ $b -gt 307200 ] && w="  over 300 KB"
  printf '  %-36s %6d KB%s\n' "$f" $(( (b + 1023) / 1024 )) "$w"
done
base=$(( $(stat -f %z index.html) + $(stat -f %z site.css) ))
for ref in $(grep -oE '"assets/[^"?]+' index.html | tr -d '"' | sort -u); do
  b=$(stat -f %z "$ref" 2>/dev/null || echo 0)
  case "$ref" in
    *.webp) total_webp=$((total_webp + b)) ;;
    *.png) total_png=$((total_png + b)) ;;
    *) base=$((base + b)) ;;
  esac
done
echo
echo "Page weight, without the Fontshare font"
printf '  with WebP images   %5d KB\n' $(( (base + total_webp + 1023) / 1024 ))
printf '  with PNG images    %5d KB\n' $(( (base + total_png + 1023) / 1024 ))
echo
if [ $fails -gt 0 ]; then echo "$fails check(s) failed"; exit 1; fi
echo "All checks passed"
