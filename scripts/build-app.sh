#!/bin/bash
# Builds the Clipy.app bundle (release, ad-hoc signed).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

# Usage: ./scripts/build-app.sh [release|debug] [version]
#   version overrides CFBundleShortVersionString (default 1.0.0)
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
    VERSION="1.0.0"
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

if [ -f "$PROJECT_ROOT/Resources/AppIcon.icns" ]; then
    cp "$PROJECT_ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

echo "==> Ad-hoc code signing"
codesign --force --sign - "$APP" 2>/dev/null || echo "(codesign unavailable — app will still run locally)"

echo "==> Done: $APP"
echo "note: ad-hoc re-signing invalidates prior Accessibility grants — re-tick Clipy in System Settings → Accessibility after rebuilding."
