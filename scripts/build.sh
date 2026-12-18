#!/usr/bin/env bash
# Build and sign Printou.app, then optionally install it in /Applications.
#   ./scripts/build.sh                  → build/Printou.app
#   ./scripts/build.sh --install        → also copy to /Applications and launch
#   ./scripts/build.sh --print-identity → show which identity would sign the app
#   ./scripts/build.sh --sign <app>     → sign an existing bundle without rebuilding
#
# Prefer PRINTOU_SIGN_IDENTITY ("-" for ad hoc), then the "Printou" certificate
# from scripts/make-signing-cert.sh, then Apple Development/Developer ID, then ad hoc.
# macOS ties permissions to the signing requirement, so use the release certificate
# across builds. PRINTOU_SIGN_KEYCHAIN=<file> limits lookup and signing to one keychain.
set -euo pipefail

SIGN_TARGET=""
if [ "${1:-}" = "--sign" ]; then
  [ -d "${2:-}" ] || { echo "usage: scripts/build.sh --sign <app>" >&2; exit 2; }
  SIGN_TARGET="$(cd "$2" && pwd -P)"
fi
cd "$(dirname "$0")/.."

KEYCHAIN_ARGS=()
if [ -n "${PRINTOU_SIGN_KEYCHAIN:-}" ]; then KEYCHAIN_ARGS=("$PRINTOU_SIGN_KEYCHAIN"); fi

# Print the identity for codesign --sign to stdout and warnings to stderr.
choose_identity() {
  if [ -n "${PRINTOU_SIGN_IDENTITY:-}" ]; then echo "$PRINTOU_SIGN_IDENTITY"; return; fi
  local id
  # Omit -v to include the self-signed Printou identity. Sign by SHA-1.
  id="$(security find-identity -p codesigning ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} 2>/dev/null |
    awk -F'"' '$2 == "Printou" && !/EXPIRED|REVOKED/ {split($1, f, " "); print f[2]; exit}')"
  if [ -n "$id" ]; then echo "$id"; return; fi
  id="$(security find-identity -v -p codesigning ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} 2>/dev/null |
    awk -F'"' '/Apple Development|Developer ID Application/{print $2; exit}')"
  echo "WARNING: No \"Printou\" certificate. Using ${id:-ad-hoc}. macOS permissions will not persist across builds. Run scripts/make-signing-cert.sh to create the certificate." >&2
  echo "${id:--}"
}

sign_app() {
  local app="$1" identity
  identity="$(choose_identity)"
  local args=(--force --options runtime --entitlements Resources/Printou.entitlements --sign "$identity")
  if [ "$identity" != "-" ] && [ ${#KEYCHAIN_ARGS[@]} -gt 0 ]; then args+=(--keychain "${KEYCHAIN_ARGS[0]}"); fi
  codesign "${args[@]}" "$app"
  if [ "$identity" = "-" ]; then echo "Signed with: ad-hoc"; else echo "Signed with: $identity"; fi
  codesign --verify --strict "$app" && echo "OK: $app"
}

case "${1:-}" in
  --print-identity) choose_identity; exit 0 ;;
  --sign) sign_app "$SIGN_TARGET"; exit 0 ;;
esac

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

# A stable signing identity preserves macOS permissions across builds.
sign_app "$APP"

if [ "${1:-}" = "--install" ]; then
  pkill -x Printou 2>/dev/null || true
  rm -rf /Applications/Printou.app
  cp -R "$APP" /Applications/Printou.app
  open /Applications/Printou.app
  echo "Installed in /Applications/Printou.app"
fi
