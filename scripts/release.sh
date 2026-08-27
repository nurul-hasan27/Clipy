#!/bin/bash
# Creates a distributable Clipy.dmg (drag Clipy.app → Applications).
# Usage: ./scripts/release.sh [version]
#   version optionally overrides CFBundleShortVersionString (e.g. 1.0.0)
# Output: build/Clipy.dmg (and build/Clipy.app)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

VERSION_ARG="${1:-}"
if [ -n "$VERSION_ARG" ]; then
    # Validate version looks like X.Y or X.Y.Z (allow pre-release suffix)
    if ! [[ "$VERSION_ARG" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?([-.+][0-9A-Za-z.-]+)?$ ]]; then
        echo "error: version argument '$VERSION_ARG' does not look like a version (expected e.g. 1.0.0)" >&2
        exit 1
    fi
    export CLIPY_VERSION="$VERSION_ARG"
    echo "==> Version override: $CLIPY_VERSION"
fi

APP="$PROJECT_ROOT/build/Clipy.app"
DMG="$PROJECT_ROOT/build/Clipy.dmg"
STAGING_DIR=""

cleanup() {
    if [ -n "${STAGING_DIR:-}" ] && [ -d "$STAGING_DIR" ]; then
        rm -rf "$STAGING_DIR"
    fi
    # Detach any mounted Clipy volume that we mounted for verification
    # (don't fail if not mounted)
    hdiutil detach "/Volumes/Clipy" 2>/dev/null || true
}
trap cleanup EXIT

echo "==> Clipy release build"
echo "    Project root: $PROJECT_ROOT"

# --- Preflight: required tools ---
for cmd in swift hdiutil codesign; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "error: required tool '$cmd' not found in PATH" >&2
        exit 1
    fi
done

# --- Step 1-4: Build Clipy.app via existing logic (includes ad-hoc signing) ---
echo "==> Building Clipy.app (release)"
if [ -n "${CLIPY_VERSION:-}" ]; then
    "$PROJECT_ROOT/scripts/build-app.sh" release "$CLIPY_VERSION"
else
    "$PROJECT_ROOT/scripts/build-app.sh" release
fi

# --- Step 5: Validate Clipy.app ---
echo "==> Validating $APP"
if [ ! -d "$APP" ]; then
    echo "error: $APP does not exist after build" >&2
    exit 1
fi
if [ ! -d "$APP/Contents" ]; then
    echo "error: $APP is not a valid app bundle (missing Contents)" >&2
    exit 1
fi
EXECUTABLE="$APP/Contents/MacOS/Clipy"
if [ ! -f "$EXECUTABLE" ]; then
    echo "error: expected executable $EXECUTABLE not found" >&2
    exit 1
fi
if [ ! -x "$EXECUTABLE" ]; then
    echo "error: $EXECUTABLE is not executable" >&2
    exit 1
fi
if [ ! -f "$APP/Contents/Info.plist" ]; then
    echo "error: $APP/Contents/Info.plist missing" >&2
    exit 1
fi
echo "    Found executable: $EXECUTABLE"
echo "    Bundle identifier: $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Contents/Info.plist" 2>/dev/null || echo 'unknown')"
echo "    Version: $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null || echo 'unknown') ($(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$APP/Contents/Info.plist" 2>/dev/null || echo 'unknown'))"

echo "==> Verifying code signature (ad-hoc)"
if codesign --verify --verbose=2 "$APP" 2>&1; then
    echo "    codesign --verify: OK (ad-hoc signature valid on disk)"
else
    echo "    codesign --verify: FAILED" >&2
    # Ad-hoc signature should verify; treat as error
    exit 1
fi

echo "    Checking Gatekeeper assessment (expected to fail for ad-hoc, not fatal)"
if spctl --assess --type execute --verbose "$APP" 2>&1; then
    echo "    spctl: accepted (unexpected for ad-hoc, but OK)"
else
    echo "    spctl: rejected (expected for ad-hoc / non-notarized build — not fatal)"
fi

# --- Step 6-8: Create DMG staging ---
echo "==> Preparing DMG staging directory"
STAGING_DIR="$(mktemp -d /tmp/clipy-dmg-staging-XXXXXX)"
echo "    Staging: $STAGING_DIR"

# Use ditto to preserve resource forks / permissions reliably
echo "    Copying Clipy.app → staging"
ditto "$APP" "$STAGING_DIR/Clipy.app"

# Create Applications symlink (must point to /Applications, not a copy)
echo "    Creating Applications symlink"
ln -s /Applications "$STAGING_DIR/Applications"

# Verify staging contents before creating DMG
echo "==> Verifying staging contents"
if [ ! -d "$STAGING_DIR/Clipy.app" ]; then
    echo "error: staging Clipy.app missing" >&2
    exit 1
fi
if [ ! -L "$STAGING_DIR/Applications" ]; then
    echo "error: Applications symlink missing in staging" >&2
    exit 1
fi
LINK_TARGET="$(readlink "$STAGING_DIR/Applications")"
if [ "$LINK_TARGET" != "/Applications" ]; then
    echo "error: Applications symlink points to '$LINK_TARGET' expected '/Applications'" >&2
    exit 1
fi
echo "    Staging contains:"
ls -la "$STAGING_DIR"

# --- Step 9-10: Create DMG ---
echo "==> Creating DMG"
mkdir -p "$(dirname "$DMG")"
# Remove old DMG first so hdiutil -ov is clean and we can detect failure
rm -f "$DMG"

# hdiutil create -volname Clipy -srcfolder staging -ov -format UDZO
if ! hdiutil create -volname "Clipy" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG" 2>&1; then
    echo "error: hdiutil create failed" >&2
    exit 1
fi

# --- Step: Validate DMG ---
echo "==> Validating DMG"

if [ ! -f "$DMG" ]; then
    echo "error: DMG not created at $DMG" >&2
    exit 1
fi
echo "    DMG created: $DMG ($(du -h "$DMG" | cut -f1))"

# hdiutil imageinfo (informational, not fatal but should succeed)
echo "    Checking DMG readability (hdiutil imageinfo)"
if ! hdiutil imageinfo "$DMG" >/dev/null 2>&1; then
    echo "error: hdiutil imageinfo failed — DMG unreadable" >&2
    exit 1
fi
echo "    hdiutil imageinfo: OK"

# Mount and verify contents
echo "    Mounting DMG for verification"
ATTACH_OUTPUT="$(hdiutil attach -readonly -nobrowse "$DMG" 2>&1)"
echo "$ATTACH_OUTPUT"
# Extract mount point: last column of the Apple_APFS line
MOUNT_POINT="$(echo "$ATTACH_OUTPUT" | grep "Apple_APFS" | tail -1 | awk '{print $3}')"
# Fallback: try to find /Volumes/Clipy*
if [ -z "$MOUNT_POINT" ] || [ ! -d "$MOUNT_POINT" ]; then
    # hdiutil on some macOS versions tabs separate fields
    MOUNT_POINT="$(echo "$ATTACH_OUTPUT" | grep "/Volumes/" | awk '{for(i=1;i<=NF;i++) if($i ~ /^\/Volumes\//) print $i}' | tail -1)"
fi
if [ -z "$MOUNT_POINT" ]; then
    MOUNT_POINT="/Volumes/Clipy"
fi
if [ ! -d "$MOUNT_POINT" ]; then
    echo "error: could not determine mount point after attach (tried $MOUNT_POINT)" >&2
    echo "$ATTACH_OUTPUT" >&2
    exit 1
fi
echo "    Mounted at: $MOUNT_POINT"
echo "    Contents of mounted DMG:"
ls -la "$MOUNT_POINT"

VERIFY_FAILED=0
if [ ! -d "$MOUNT_POINT/Clipy.app" ]; then
    echo "error: Clipy.app not found inside mounted DMG" >&2
    VERIFY_FAILED=1
else
    echo "    ✓ Clipy.app present in DMG"
fi
if [ ! -L "$MOUNT_POINT/Applications" ]; then
    echo "error: Applications symlink not found inside mounted DMG" >&2
    VERIFY_FAILED=1
else
    LINK_TARGET_MOUNTED="$(readlink "$MOUNT_POINT/Applications")"
    if [ "$LINK_TARGET_MOUNTED" != "/Applications" ]; then
        echo "error: mounted Applications symlink points to '$LINK_TARGET_MOUNTED' expected '/Applications'" >&2
        VERIFY_FAILED=1
    else
        echo "    ✓ Applications symlink → /Applications"
    fi
fi

# Verify the Clipy.app inside the DMG is still a valid bundle
if [ -f "$MOUNT_POINT/Clipy.app/Contents/MacOS/Clipy" ]; then
    echo "    ✓ Clipy executable present inside DMG"
else
    echo "error: Clipy executable missing inside DMG" >&2
    VERIFY_FAILED=1
fi

# Detach
echo "    Detaching $MOUNT_POINT"
if ! hdiutil detach "$MOUNT_POINT" 2>&1; then
    # Try force detach
    sleep 1
    hdiutil detach "$MOUNT_POINT" -force 2>&1 || echo "warning: hdiutil detach failed, continuing" >&2
fi

if [ "$VERIFY_FAILED" -ne 0 ]; then
    echo "error: DMG verification failed" >&2
    exit 1
fi

# Also keep a persistent staging copy at build/dmg for inspection (optional, not required for release)
PERSISTENT_STAGING="$PROJECT_ROOT/build/dmg"
echo "==> Syncing persistent staging copy for inspection: $PERSISTENT_STAGING"
rm -rf "$PERSISTENT_STAGING"
mkdir -p "$PERSISTENT_STAGING"
ditto "$APP" "$PERSISTENT_STAGING/Clipy.app"
ln -s /Applications "$PERSISTENT_STAGING/Applications"

# Clear temp staging so trap doesn't double-delete persistent
rm -rf "$STAGING_DIR"
STAGING_DIR=""

# --- Success ---
echo ""
echo "✅ Release build complete"
echo "   App: $APP"
echo "   DMG: $DMG"
echo ""
echo "   To install:"
echo "     1) Open $DMG"
echo "     2) Drag Clipy.app → Applications"
echo "     3) Launch Clipy from Applications (or Spotlight)"
echo ""
echo "   Note: This build is ad-hoc signed (no Apple Developer account)."
echo "   On first launch macOS may show an unidentified developer warning."
echo "   Right-click Clipy.app → Open → Open, or System Settings → Privacy & Security → Open Anyway."
echo ""
# Print exact path as required
echo "$DMG"
