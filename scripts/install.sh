#!/usr/bin/env bash
# Instala (ou atualiza) o Printou a partir da última versão publicada no GitHub.
#   curl -fsSL --retry 3 https://raw.githubusercontent.com/LucasRuon/printou/main/scripts/install.sh | bash
#
# Baixa o DMG com curl (que não marca o arquivo como "baixado da internet"), confere o SHA-256,
# copia o app para /Applications, tira a quarentena do macOS (o app não é notarizado) e abre.
# Variáveis opcionais: PRINTOU_VERSION=1.2.3 (versão específica), PRINTOU_DEST=~/Applications.
set -euo pipefail

REPO="LucasRuon/printou"
DEST="${PRINTOU_DEST:-/Applications}"
if [ -z "${PRINTOU_DEST:-}" ] && [ ! -e "$DEST/Printou.app" ] && [ -d "$HOME/Applications/Printou.app" ]; then
  DEST="$HOME/Applications"
fi
APP="$DEST/Printou.app"

erro() { echo "Erro: $*" >&2; exit 1; }
info() { echo "▸ $*"; }
eh_printou() { [ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null)" = "app.printou.Printou" ]; }
versao() { plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist" 2>/dev/null; }

[ "$(uname -s)" = "Darwin" ] || erro "o Printou é só para macOS."
[ "$(uname -m)" = "arm64" ] || erro "o Printou exige Apple Silicon (arm64)."
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MAJOR" -ge 26 ] || erro "o Printou exige macOS 26 (Tahoe) ou mais novo; este é o $(sw_vers -productVersion)."

# Descobre a versão: a URL final de /releases/latest termina em /tag/vX.Y.Z (sem usar a API, sem limite de acesso).
if [ -n "${PRINTOU_VERSION:-}" ]; then
  VERSION="${PRINTOU_VERSION#v}"
else
  URL_FINAL="$(curl -fsSL --retry 3 -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest")" \
    || erro "não consegui consultar a última versão."
  VERSION="${URL_FINAL##*/v}"
fi
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || erro "não consegui descobrir uma versão válida."

if [ -e "$APP" ] || [ -L "$APP" ]; then
  eh_printou "$APP" || erro "já existe outro item em $APP. Ele não foi alterado."
  ATUAL="$(versao "$APP" || true)"
  # Uma versão explícita permite reinstalar ou voltar a uma versão anterior.
  if [ -z "${PRINTOU_VERSION:-}" ] && [[ "$ATUAL" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] &&
     [ "$(printf '%s\n' "$ATUAL" "$VERSION" | sort -V | tail -n 1)" = "$ATUAL" ] &&
     [ -x "$APP/Contents/MacOS/Printou" ] && codesign --verify --strict "$APP" 2>/dev/null; then
    info "Printou $ATUAL já está atualizado em $APP (última versão publicada: $VERSION)."
    exit 0
  fi
  info "Atualizando o Printou ${ATUAL:-instalado} para $VERSION em ${DEST}…"
else
  info "Instalando o Printou $VERSION em ${DEST}…"
fi

NOME="Printou-$VERSION.dmg"
BASE="https://github.com/$REPO/releases/download/v$VERSION"
TMP="$(mktemp -d)"
MP="$TMP/disco"
STAGE=""
SUDO=""
mkdir -p "$MP"

cleanup() {
  if [ -n "$STAGE" ]; then
    if [ ! -e "$APP" ] && $SUDO test -d "$STAGE/anterior.app"; then
      $SUDO mv "$STAGE/anterior.app" "$APP" || erro "recupere o app anterior em $STAGE/anterior.app"
    fi
    $SUDO rm -rf "$STAGE"
  fi
  hdiutil detach "$MP" -quiet -force 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

info "Baixando o Printou ${VERSION}…"
curl -fL --retry 3 --progress-bar -o "$TMP/$NOME" "$BASE/$NOME" || erro "não consegui baixar $BASE/$NOME"

info "Conferindo a integridade (SHA-256)…"
curl -fsSL --retry 3 -o "$TMP/$NOME.sha256" "$BASE/$NOME.sha256" || erro "não consegui baixar o SHA-256 da versão $VERSION."
ESPERADO="$(awk 'NR == 1 {print $1}' "$TMP/$NOME.sha256")"
OBTIDO="$(shasum -a 256 "$TMP/$NOME" | awk '{print $1}')"
[ "$ESPERADO" = "$OBTIDO" ] || erro "o SHA-256 não confere (esperado $ESPERADO, obtido $OBTIDO)."

info "Montando o disco…"
hdiutil attach "$TMP/$NOME" -nobrowse -readonly -quiet -mountpoint "$MP" || erro "não consegui montar o DMG."
eh_printou "$MP/Printou.app" || erro "o DMG não contém o Printou.app."
[ "$(versao "$MP/Printou.app")" = "$VERSION" ] \
  || erro "o app no DMG não corresponde à versão $VERSION."

# Só trocar a instalação depois de copiar e validar a nova no mesmo volume.
mkdir -p "$DEST"
[ -w "$DEST" ] || SUDO="sudo"
STAGE="$($SUDO mktemp -d "$DEST/.printou.XXXXXX")"
# O FinderInfo do volume HFS+ invalida a verificação estrita se acompanhar a cópia.
$SUDO /bin/cp -RX "$MP/Printou.app" "$STAGE/Printou.app"
$SUDO codesign --verify --strict "$STAGE/Printou.app" || erro "a assinatura do app é inválida."
$SUDO xattr -dr com.apple.quarantine "$STAGE/Printou.app" 2>/dev/null || true

if [ -d "$APP" ] && pgrep -x Printou >/dev/null 2>&1; then
  info "Fechando o Printou em execução…"
  osascript -e 'tell application "Printou" to quit' >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Printou >/dev/null 2>&1 || break; sleep 0.5; done
  if pgrep -x Printou >/dev/null 2>&1; then
    erro "feche o Printou e execute o comando de novo."
  fi
fi

# Requisito de assinatura ("# designated => cdhash …" no ad-hoc, "designated => identifier …" com certificado).
# O do app novo vem do disco montado: com sudo, o STAGE pertence ao root e o usuário não o lê.
requisito() { codesign -d -r- "$1" 2>&1 | sed -n 's/^#* *designated => //p' || true; }
HAD_APP=0
OLD_REQUIREMENT=""
if [ -d "$APP" ]; then
  HAD_APP=1
  OLD_REQUIREMENT="$(requisito "$APP")"
fi
NEW_REQUIREMENT="$(requisito "$MP/Printou.app")"

if [ -d "$APP" ]; then
  $SUDO mv "$APP" "$STAGE/anterior.app"
fi
$SUDO mv "$STAGE/Printou.app" "$APP"

if [ "$HAD_APP" = 1 ] && { [ -z "$OLD_REQUIREMENT" ] || [ "$OLD_REQUIREMENT" != "$NEW_REQUIREMENT" ]; }; then
  info "A assinatura do Printou mudou: o macOS vai pedir as permissões de novo, uma última vez."
  if ! tccutil reset All app.printou.Printou; then
    info "As permissões antigas do Printou podem ser removidas em Ajustes › Privacidade e Segurança."
  fi
fi

info "Pronto: Printou $VERSION instalado em $APP"
open "$APP"
