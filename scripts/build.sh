#!/usr/bin/env bash
# Build and sign Printou.app, then optionally install it in /Applications.
#   ./scripts/build.sh            → build/Printou.app
#   ./scripts/build.sh --install  → also copy to /Applications and launch
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64

APP="build/Printou.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --arch arm64 --show-bin-path)/Printou" "$APP/Contents/MacOS/Printou"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

if [ ! -f Resources/AppIcon.icns ]; then
  TMP="$(mktemp -d)"
  swift scripts/make-icon.swift "$TMP" >/dev/null
  iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
  rm -rf "$TMP"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# A stable signing identity preserves Screen Recording permission across builds.
IDENTITY="${PRINTOU_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development|Developer ID Application/{print $2; exit}')}"
codesign --force --options runtime --entitlements Resources/Printou.entitlements --sign "${IDENTITY:--}" "$APP"
echo "Signed with: ${IDENTITY:-ad-hoc}"
codesign --verify --strict "$APP" && echo "OK: $APP"

if [ "${1:-}" = "--install" ]; then
  pkill -x Printou 2>/dev/null || true
  rm -rf /Applications/Printou.app
  cp -R "$APP" /Applications/Printou.app
  open /Applications/Printou.app
  echo "Installed in /Applications/Printou.app"
fi
