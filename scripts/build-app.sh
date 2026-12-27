#!/bin/bash
# Builds and signs the Clipy.app bundle.
# Signing: uses CLIPY_SIGN_IDENTITY if set ("-" = ad-hoc), else this Mac's
# "Developer ID Application" certificate, else ad-hoc. A certificate keeps the
# app's identity stable, so macOS permissions survive rebuilds.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

# Usage: ./scripts/build-app.sh [release|debug] [version]
#   version overrides CFBundleShortVersionString (default 2.0.1)
CONFIG="${1:-release}"
# Support calling with just a version: ./scripts/build-app.sh 1.2.3
if [[ "$CONFIG" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
    VERSION_OVERRIDE="$CONFIG"
    CONFIG="release"
else
    VERSION_OVERRIDE="${2:-}"
fi

echo "==> swift build -c $CONFIG"
swift build -c "$CONFIG" --product Clipy

BIN="$PROJECT_ROOT/.build/$CONFIG/Clipy"
APP="$PROJECT_ROOT/build/Clipy.app"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [ -n "${VERSION_OVERRIDE:-}" ]; then
    VERSION="$VERSION_OVERRIDE"
elif [ -n "${CLIPY_VERSION:-}" ]; then
    VERSION="$CLIPY_VERSION"
else
    VERSION="2.0.1"
fi
BUILD="$(git -C "$PROJECT_ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>Clipy</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>com.clipy.app</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Clipy</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Local-first clipboard manager. Your data never leaves this Mac.</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key><string>com.clipy.app</string>
            <key>CFBundleURLSchemes</key>
            <array><string>clipy</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST

cat > "$APP/Contents/PkgInfo" <<PKG
APPL????
PKG

cp "$BIN" "$APP/Contents/MacOS/Clipy"

for resource in AppIcon.icns Assets.car LogoLight.png LogoDark.png; do
    cp "$PROJECT_ROOT/Resources/$resource" "$APP/Contents/Resources/$resource"
done

IDENTITY="${CLIPY_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/Developer ID Application/ {print $2; exit}')}"
IDENTITY="${IDENTITY:--}"
if [ "$IDENTITY" = "-" ]; then
    echo "==> Ad-hoc code signing"
    codesign --force --sign - "$APP" 2>/dev/null || echo "(codesign unavailable — app will still run locally)"
    echo "note: ad-hoc signing invalidates prior Accessibility grants — remove and re-add Clipy in System Settings → Accessibility."
else
    echo "==> Signing with certificate"
    codesign --force --timestamp=none --sign "$IDENTITY" "$APP"
fi

echo "==> Done: $APP"
