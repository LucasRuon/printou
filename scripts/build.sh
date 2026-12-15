#!/usr/bin/env bash
# Compila o Printou, monta o .app, assina e (opcional) instala em /Applications.
#   ./scripts/build.sh            → build/Printou.app
#   ./scripts/build.sh --install  → também copia para /Applications e abre
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64

APP="build/Printou.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --arch arm64 --show-bin-path)/Printou" "$APP/Contents/MacOS/Printou"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [ ! -f Resources/AppIcon.icns ]; then
  TMP="$(mktemp -d)"
  swift scripts/make-icon.swift "$TMP" >/dev/null
  iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
  rm -rf "$TMP"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Uma identidade estável mantém a permissão de Gravação de Tela entre builds.
IDENTITY="${PRINTOU_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development|Developer ID Application/{print $2; exit}')}"
codesign --force --options runtime --entitlements Resources/Printou.entitlements --sign "${IDENTITY:--}" "$APP"
echo "Assinado com: ${IDENTITY:-ad-hoc}"
codesign --verify --strict "$APP" && echo "OK: $APP"

if [ "${1:-}" = "--install" ]; then
  pkill -x Printou 2>/dev/null || true
  rm -rf /Applications/Printou.app
  cp -R "$APP" /Applications/Printou.app
  open /Applications/Printou.app
  echo "Instalado em /Applications/Printou.app"
fi
