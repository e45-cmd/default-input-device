#!/bin/bash
set -euo pipefail

# This script styles an already-built DMG with proper icon layout.
# Run this from your terminal (not from Claude Code) so macOS can
# show the Finder automation permission prompt.

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/.build"
DMG_RW="$BUILD_DIR/DefaultInputDevice-rw.dmg"
DMG_OUTPUT="$PROJECT_DIR/DefaultInputDevice.dmg"
VOL_NAME="Default Input Device"
APP_NAME="Default Input Device.app"
MOUNT_DIR="/Volumes/$VOL_NAME"

if [ ! -f "$DMG_OUTPUT" ]; then
    echo "No DMG found. Run 'make dmg' first."
    exit 1
fi

echo "==> Converting DMG to read-write..."
rm -f "$DMG_RW"
hdiutil convert "$DMG_OUTPUT" -format UDRW -o "$DMG_RW" > /dev/null

echo "==> Mounting..."
hdiutil attach "$DMG_RW" -readwrite -noverify -noautoopen > /dev/null

echo "==> Styling DMG window (grant Finder permission if prompted)..."
osascript <<APPLESCRIPT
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

echo "==> Unmounting..."
sync
hdiutil detach "$MOUNT_DIR" > /dev/null

echo "==> Converting back to compressed DMG..."
rm -f "$DMG_OUTPUT"
hdiutil convert "$DMG_RW" -format UDZO -o "$DMG_OUTPUT" > /dev/null
rm -f "$DMG_RW"

echo ""
echo "Done! Styled DMG: $DMG_OUTPUT"
echo "Size: $(du -h "$DMG_OUTPUT" | cut -f1)"
