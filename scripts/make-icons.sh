#!/bin/bash
# Regenerates every icon resource from Resources/Logo/{light,dark}.png.
# Needs full Xcode (actool). The results are committed, so building Clipy
# itself only needs the command-line tools.
#   Resources/Assets.car     light + dark app icon (macOS 26 and later)
#   Resources/AppIcon.icns   light app icon (earlier macOS)
#   Resources/Logo{Light,Dark}.png   logo shown inside the app
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../Resources"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swiftc -O ../scripts/icongen.swift -o "$WORK/icongen"

"$WORK/icongen" crop Logo/light.png AppIcon.icon/Assets/light.png
"$WORK/icongen" crop Logo/dark.png AppIcon.icon/Assets/dark.png
"$WORK/icongen" resize Logo/light.png LogoLight.png 512
"$WORK/icongen" resize Logo/dark.png LogoDark.png 512

mkdir "$WORK/out" "$WORK/AppIcon.iconset"
xcrun actool AppIcon.icon --compile "$WORK/out" --app-icon AppIcon --platform macosx \
    --minimum-deployment-target 13.0 --output-partial-info-plist "$WORK/info.plist" --errors --warnings
cp "$WORK/out/Assets.car" Assets.car

for side in 16 32 128 256 512; do
    "$WORK/icongen" resize Logo/light.png "$WORK/AppIcon.iconset/icon_${side}x${side}.png" $side
    "$WORK/icongen" resize Logo/light.png "$WORK/AppIcon.iconset/icon_${side}x${side}@2x.png" $((side * 2))
done
iconutil -c icns "$WORK/AppIcon.iconset" -o AppIcon.icns
echo "Icons updated."
