#!/bin/bash
# Renders Resources/Installer/background.html to the picture behind the icons
# in Clipy.dmg, for normal and Retina displays. Needs Google Chrome.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../Resources/Installer"
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
for scale in 1 2; do
    "$CHROME" --headless=new --user-data-dir="$WORK/$scale" --no-first-run --disable-extensions --hide-scrollbars \
        --force-device-scale-factor=$scale --window-size=740,484 \
        --screenshot="$WORK/$scale.png" "file://$PWD/background.html" >/dev/null 2>&1 &
    browser=$!
    # Chrome may linger after it has saved the picture.
    for _ in $(seq 40); do [ -s "$WORK/$scale.png" ] && break; sleep 0.5; done
    sleep 0.5; kill $browser 2>/dev/null || true; wait $browser 2>/dev/null || true
    sips -s dpiWidth $((72 * scale)) -s dpiHeight $((72 * scale)) "$WORK/$scale.png" >/dev/null
done
tiffutil -cathidpicheck "$WORK/1.png" "$WORK/2.png" -out background.tiff
