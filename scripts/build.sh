#!/usr/bin/env bash
# Compila o Printou, monta o .app, assina e (opcional) instala em /Applications.
#   ./scripts/build.sh            → build/Printou.app
#   ./scripts/build.sh --install  → também copia para /Applications e abre
#   ./scripts/build.sh --print-identity → só imprime a identidade que assinaria (sem compilar)
#   ./scripts/build.sh --sign <app>     → só assina um .app já montado (sem compilar)
#
# Identidade, nesta ordem: PRINTOU_SIGN_IDENTITY (se definida; "-" é ad-hoc) > certificado "Printou"
# (scripts/make-signing-cert.sh) > Apple Development/Developer ID > ad-hoc. O macOS liga as permissões
# (Gravação de Tela etc.) ao requisito de assinatura: só o "Printou", o mesmo da release, as mantém entre
# builds e versões. PRINTOU_SIGN_KEYCHAIN=<arquivo> restringe a busca e o codesign a esse keychain (CI e testes).
set -euo pipefail

SIGN_TARGET=""
if [ "${1:-}" = "--sign" ]; then
  [ -d "${2:-}" ] || { echo "uso: scripts/build.sh --sign <app>" >&2; exit 2; }
  SIGN_TARGET="$(cd "$2" && pwd -P)"
fi
cd "$(dirname "$0")/.."

KEYCHAIN_ARGS=()
if [ -n "${PRINTOU_SIGN_KEYCHAIN:-}" ]; then KEYCHAIN_ARGS=("$PRINTOU_SIGN_KEYCHAIN"); fi

# Imprime a identidade (o que vai no --sign do codesign); avisos vão para o stderr.
choose_identity() {
  if [ -n "${PRINTOU_SIGN_IDENTITY:-}" ]; then echo "$PRINTOU_SIGN_IDENTITY"; return; fi
  local id
  # Sem -v: o "Printou" é autoassinado e o -v esconde identidades não confiáveis. Assina pelo SHA-1.
  id="$(security find-identity -p codesigning ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} 2>/dev/null |
    awk -F'"' '$2 == "Printou" && !/EXPIRED|REVOKED/ {split($1, f, " "); print f[2]; exit}')"
  if [ -n "$id" ]; then echo "$id"; return; fi
  id="$(security find-identity -v -p codesigning ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} 2>/dev/null |
    awk -F'"' '/Apple Development|Developer ID Application/{print $2; exit}')"
  echo "AVISO: sem o certificado \"Printou\", assinando com ${id:-ad-hoc}: as permissões do macOS (Gravação de Tela etc.) não vão persistir entre builds. Crie o certificado com scripts/make-signing-cert.sh." >&2
  echo "${id:--}"
}

sign_app() {
  local app="$1" identity
  identity="$(choose_identity)"
  local args=(--force --options runtime --entitlements Resources/Printou.entitlements --sign "$identity")
  if [ "$identity" != "-" ] && [ ${#KEYCHAIN_ARGS[@]} -gt 0 ]; then args+=(--keychain "${KEYCHAIN_ARGS[0]}"); fi
  codesign "${args[@]}" "$app"
  if [ "$identity" = "-" ]; then echo "Assinado com: ad-hoc"; else echo "Assinado com: $identity"; fi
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

if [ ! -f Resources/AppIcon.icns ]; then
  TMP="$(mktemp -d)"
  swift scripts/make-icon.swift "$TMP" >/dev/null
  iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
  rm -rf "$TMP"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Uma identidade estável mantém as permissões do macOS entre builds.
sign_app "$APP"

if [ "${1:-}" = "--install" ]; then
  pkill -x Printou 2>/dev/null || true
  rm -rf /Applications/Printou.app
  cp -R "$APP" /Applications/Printou.app
  open /Applications/Printou.app
  echo "Instalado em /Applications/Printou.app"
fi
