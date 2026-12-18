#!/usr/bin/env bash
# Gera o instalador .dmg do Printou (assinado pelo build.sh, sem notarização), com a janela de instalação
# (fundo, seta, Printou.app e atalho para Aplicativos) e o ícone do app no disco.
#   ./scripts/make-dmg.sh   → build/Printou-<versão>.dmg e build/Printou-<versão>.dmg.sha256
#   PRINTOU_EXIGIR_DMG_ESTILIZADO=1 falha em vez de entregar o DMG sem fundo (usado na release).
#
# A janela é estilizada pelo Finder (AppleScript), então precisa de uma sessão gráfica aberta e abre
# uma janela por alguns segundos. Se isso falhar, o script avisa e entrega o DMG simples.
set -euo pipefail
cd "$(dirname "$0")/.."

# Assina com a identidade que o build.sh escolher: o certificado "Printou" (no CI, o ci-signing.sh define
# PRINTOU_SIGN_IDENTITY e PRINTOU_SIGN_KEYCHAIN). O mesmo certificado em toda versão mantém as permissões do macOS.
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
trap cleanup EXIT

if [ -d "$MP" ]; then
  echo "Já existe um disco \"$VOL\" montado em $MP. Ejete-o e rode de novo." >&2
  exit 1
fi

mkdir -p "$STAGE/.background"
cp -R "$APP" "$STAGE/Printou.app"
ln -s /Applications "$STAGE/Applications"
# Fundo com versão 1x e 2x (Retina) num TIFF só.
tiffutil -cathidpicheck scripts/dmg/background.png scripts/dmg/background@2x.png -out "$STAGE/.background/background.tiff" 2>/dev/null

rm -f "$RW" "$DMG"
hdiutil create -volname "$VOL" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW" >/dev/null
hdiutil attach "$RW" -readwrite -noverify -noautoopen >/dev/null

# Janela: 660x400 de conteúdo, ícones nos mesmos pontos do fundo (scripts/dmg/make-background.py).
if ! osascript >/dev/null <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOL"
    open
    delay 1
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 548}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 128
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "Printou.app" of container window to {170, 190}
    set position of item "Applications" of container window to {490, 190}
    close
    open
    update without registering applications
    delay 2
    close
  end tell
end tell
APPLESCRIPT
then
  if [ "${PRINTOU_EXIGIR_DMG_ESTILIZADO:-}" = 1 ]; then
    echo "ERRO: não consegui estilizar a janela do instalador; uma release não sai com o DMG sem fundo." >&2
    exit 1
  fi
  echo "AVISO: não consegui estilizar a janela do instalador (o Finder recusou o AppleScript). O DMG sai sem fundo." >&2
fi

# Ícone do disco. Tem de vir depois do Finder: ao estilizar a janela ele apaga o .VolumeIcon.icns. O hdiutil também
# não leva esse arquivo da pasta de origem, então copia direto no volume montado.
cp Resources/AppIcon.icns "$MP/.VolumeIcon.icns"
SetFile -a C "$MP" || echo "AVISO: não consegui ligar o ícone personalizado do disco." >&2

sync
sleep 1
hdiutil detach "$MP" -quiet || hdiutil detach "$MP" -force -quiet
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
(cd build && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "OK: $DMG"
cat "$DMG.sha256"
