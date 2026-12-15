#!/usr/bin/env bash
# Instala (ou atualiza) o Printou a partir da última versão publicada no GitHub.
#   curl -fsSL https://raw.githubusercontent.com/LucasRuon/printou/main/scripts/install.sh | bash
#
# Baixa o DMG com curl (que não marca o arquivo como "baixado da internet"), confere o SHA-256,
# copia o app para /Applications, tira a quarentena do macOS (o app não é notarizado) e abre.
# Variáveis opcionais: PRINTOU_VERSION=1.1.0 (versão específica), PRINTOU_DEST=~/Applications.
set -euo pipefail

REPO="LucasRuon/printou"
DEST="${PRINTOU_DEST:-/Applications}"
APP="$DEST/Printou.app"

erro() { echo "Erro: $*" >&2; exit 1; }
info() { echo "▸ $*"; }

[ "$(uname -s)" = "Darwin" ] || erro "o Printou é só para macOS."
[ "$(uname -m)" = "arm64" ] || erro "o Printou exige Apple Silicon (arm64)."
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MAJOR" -ge 26 ] || erro "o Printou exige macOS 26 (Tahoe) ou mais novo; este é o $(sw_vers -productVersion)."

# Descobre a versão: a URL final de /releases/latest termina em /tag/vX.Y.Z (sem usar a API, sem limite de acesso).
if [ -n "${PRINTOU_VERSION:-}" ]; then
  VERSION="${PRINTOU_VERSION#v}"
else
  URL_FINAL="$(curl -fsSL -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest")" \
    || erro "não consegui consultar a última versão."
  VERSION="${URL_FINAL##*/v}"
fi
[ -n "$VERSION" ] || erro "não consegui descobrir a versão."

NOME="Printou-$VERSION.dmg"
BASE="https://github.com/$REPO/releases/download/v$VERSION"
TMP="$(mktemp -d)"
MP="$TMP/disco"
mkdir -p "$MP"

cleanup() {
  hdiutil detach "$MP" -quiet -force 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

info "Baixando o Printou ${VERSION}…"
curl -fL --progress-bar -o "$TMP/$NOME" "$BASE/$NOME" || erro "não consegui baixar $BASE/$NOME"

info "Conferindo a integridade (SHA-256)…"
if curl -fsSL -o "$TMP/$NOME.sha256" "$BASE/$NOME.sha256"; then
  ESPERADO="$(awk '{print $1}' "$TMP/$NOME.sha256")"
  OBTIDO="$(shasum -a 256 "$TMP/$NOME" | awk '{print $1}')"
  [ "$ESPERADO" = "$OBTIDO" ] || erro "o SHA-256 não confere (esperado $ESPERADO, obtido $OBTIDO)."
else
  echo "  (sem arquivo .sha256 nesta versão; pulando a conferência)"
fi

info "Montando o disco…"
hdiutil attach "$TMP/$NOME" -nobrowse -readonly -quiet -mountpoint "$MP" || erro "não consegui montar o DMG."
[ -d "$MP/Printou.app" ] || erro "o DMG não contém o Printou.app."

if pgrep -x Printou >/dev/null 2>&1; then
  info "Fechando o Printou em execução…"
  osascript -e 'tell application "Printou" to quit' >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Printou >/dev/null 2>&1 || break; sleep 0.5; done
  pkill -x Printou 2>/dev/null || true
fi

info "Copiando para ${DEST}…"
mkdir -p "$DEST"
if [ -w "$DEST" ]; then SUDO=""; else SUDO="sudo"; fi
$SUDO rm -rf "$APP"
$SUDO ditto "$MP/Printou.app" "$APP"

info "Liberando o app no macOS (removendo a quarentena)…"
$SUDO xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

info "Pronto: Printou $VERSION instalado em $APP"
open "$APP"
