#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/.build"
DMG_STAGING="$BUILD_DIR/dmg-staging"
DMG_RW="$BUILD_DIR/DefaultInputDevice-rw.dmg"
DMG_OUTPUT="$PROJECT_DIR/DefaultInputDevice.dmg"
APP_NAME="Default Input Device.app"
APP_BUNDLE="$DMG_STAGING/$APP_NAME"
VOL_NAME="Default Input Device"

echo "==> Building arm64 binary..."
cd "$PROJECT_DIR"
mkdir -p "$BUILD_DIR/universal"
swiftc -O -target arm64-apple-macos13.0 \
    -o "$BUILD_DIR/universal/default-input-device-arm64" \
    Sources/main.swift

echo "==> Building x86_64 binary..."
swiftc -O -target x86_64-apple-macos13.0 \
    -o "$BUILD_DIR/universal/default-input-device-x86_64" \
    Sources/main.swift

echo "==> Creating universal binary..."
BINARY="$BUILD_DIR/universal/default-input-device"
lipo -create \
    "$BUILD_DIR/universal/default-input-device-arm64" \
    "$BUILD_DIR/universal/default-input-device-x86_64" \
    -output "$BINARY"

echo "==> Verifying universal binary..."
file "$BINARY"
lipo -info "$BINARY"

echo "==> Creating app bundle..."
rm -rf "$DMG_STAGING"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
cp "$BINARY" "$APP_BUNDLE/Contents/MacOS/default-input-device"
chmod 755 "$APP_BUNDLE/Contents/MacOS/default-input-device"
cp "$PROJECT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

# Add symlink to /Applications for drag-to-install
ln -s /Applications "$DMG_STAGING/Applications"

echo "==> Creating DMG..."
rm -f "$DMG_RW" "$DMG_OUTPUT"

# Create a read-write DMG first (needed for Finder styling)
hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDRW \
    "$DMG_RW"

# Try to style the DMG window using AppleScript.
# This sets icon positions, window size, and view options.
# It requires Finder automation permission — if denied, the DMG still
# works fine, just without the pretty layout.
echo "==> Styling DMG window..."
MOUNT_DIR="/Volumes/$VOL_NAME"
hdiutil attach "$DMG_RW" -readwrite -noverify -noautoopen > /dev/null

if osascript <<APPLESCRIPT 2>/dev/null
tell application "Finder"
    tell disk "$VOL_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {400, 200, 900, 480}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 96
        set position of item "$APP_NAME" of container window to {120, 130}
        set position of item "Applications" of container window to {380, 130}
        close
    end tell
end tell
APPLESCRIPT
then
    echo "    Window styled successfully."
else
    echo "    Finder styling skipped (no automation permission). DMG still works."
fi

sync
hdiutil detach "$MOUNT_DIR" > /dev/null

# Convert to compressed read-only DMG
hdiutil convert "$DMG_RW" -format UDZO -o "$DMG_OUTPUT" > /dev/null
rm -f "$DMG_RW"

echo ""
echo "==> Done!"
echo "    DMG: $DMG_OUTPUT"
echo "    Size: $(du -h "$DMG_OUTPUT" | cut -f1)"
echo ""
echo "    Drag 'Default Input Device.app' to Applications to install."
