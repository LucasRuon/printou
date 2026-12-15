#!/usr/bin/env bash
# Gera o instalador .dmg do Printou (assinatura ad-hoc, sem notarização).
#   ./scripts/make-dmg.sh   → build/Printou-<versão>.dmg e build/Printou-<versão>.dmg.sha256
set -euo pipefail
cd "$(dirname "$0")/.."

# Assinatura ad-hoc: o release não carrega o certificado pessoal de quem compilou.
PRINTOU_SIGN_IDENTITY="-" ./scripts/build.sh

APP="build/Printou.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/Printou-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cp -R "$APP" "$STAGE/Printou.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "Printou $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
(cd build && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "OK: $DMG"
cat "$DMG.sha256"
