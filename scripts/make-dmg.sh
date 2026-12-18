#!/usr/bin/env bash
# Build a disk image with a custom Finder window, a first launch guide and the app icon.
#   ./scripts/make-dmg.sh → build/Printou-<version>.dmg and its .sha256 file
# Finder briefly opens a window and needs a graphical session. Require styling for
# releases with PRINTOU_REQUIRE_STYLED_DMG=1. Otherwise fall back to a plain DMG.
set -euo pipefail
cd "$(dirname "$0")/.."

# Let build.sh choose the identity. CI sets PRINTOU_SIGN_IDENTITY and PRINTOU_SIGN_KEYCHAIN.
# Using the same Printou certificate for each version preserves macOS permissions.
./scripts/build.sh

APP="build/Printou.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
VOL="Printou"
DMG="build/Printou-$VERSION.dmg"
RW="build/Printou-rw.dmg"
MP="/Volumes/$VOL"
STAGE="$(mktemp -d)"

cleanup() {
  rm -rf "$STAGE" "$RW"
  [ -d "$MP" ] && hdiutil detach "$MP" -quiet -force 2>/dev/null || true
}
if [ -d "$MP" ]; then
  rm -rf "$STAGE"
  echo "A disk named \"$VOL\" is already mounted at $MP. Eject it and try again." >&2
  exit 1
fi

trap cleanup EXIT
mkdir -p "$STAGE/.background"
cp -R "$APP" "$STAGE/Printou.app"
ln -s /Applications "$STAGE/Applications"
cp "scripts/dmg/Read Me - Leia-me.txt" "$STAGE/"
# Combine the 1x and 2x (Retina) images in one TIFF.
tiffutil -cathidpicheck scripts/dmg/background.png scripts/dmg/background@2x.png -out "$STAGE/.background/background.tiff" 2>/dev/null

rm -f "$RW" "$DMG"
hdiutil create -volname "$VOL" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW" >/dev/null
hdiutil attach "$RW" -readwrite -noverify -noautoopen >/dev/null

# Keep the 660x400 content area and icon positions in sync with scripts/dmg/make-background.py.
if ! osascript >/dev/null <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOL"
    open
    delay 1
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set pathbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 552}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 96
    set text size of viewOptions to 12
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "Printou.app" of container window to {130, 149}
    set position of item "Applications" of container window to {530, 149}
    set position of item "Read Me - Leia-me.txt" of container window to {330, 246}
    close
    open
    update without registering applications
    delay 2
    close
  end tell
end tell
APPLESCRIPT
then
  if [ "${PRINTOU_REQUIRE_STYLED_DMG:-${PRINTOU_EXIGIR_DMG_ESTILIZADO:-}}" = 1 ]; then
    echo "ERROR: Could not style the installer window. Releases require a DMG background." >&2
    exit 1
  fi
  echo "WARNING: Finder rejected the AppleScript. Building a plain DMG." >&2
fi

# Finder removes .VolumeIcon.icns when styling the window and hdiutil skips it in the
# source folder. Copy the icon directly to the mounted disk after styling.
cp Resources/AppIcon.icns "$MP/.VolumeIcon.icns"
SetFile -a C "$MP" || echo "WARNING: Could not set the custom disk icon." >&2

sync
sleep 1
hdiutil detach "$MP" -quiet || hdiutil detach "$MP" -force -quiet
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
(cd build && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "OK: $DMG"
cat "$DMG.sha256"
