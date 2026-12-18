#!/usr/bin/env bash
# Install or update Printou from the latest GitHub release.
#   curl -fsSL --retry 3 https://raw.githubusercontent.com/LucasRuon/printou/main/scripts/install.sh | bash
#
# Download the DMG with curl, verify its SHA-256, copy the app and clear its
# quarantine flag before launching. Printou is not notarized by Apple.
# Optional overrides: PRINTOU_VERSION=1.2.3 and PRINTOU_DEST=~/Applications.
set -euo pipefail

REPO="LucasRuon/printou"
DEST="${PRINTOU_DEST:-/Applications}"
if [ -z "${PRINTOU_DEST:-}" ] && [ ! -e "$DEST/Printou.app" ] && [ -d "$HOME/Applications/Printou.app" ]; then
  DEST="$HOME/Applications"
fi
APP="$DEST/Printou.app"

fail() { echo "Error: $*" >&2; exit 1; }
info() { echo "▸ $*"; }
is_printou() { [ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null)" = "app.printou.Printou" ]; }
version() { plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist" 2>/dev/null; }

[ "$(uname -s)" = "Darwin" ] || fail "Printou runs only on macOS."
[ "$(uname -m)" = "arm64" ] || fail "Printou requires Apple Silicon (arm64)."
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MAJOR" -ge 26 ] || fail "Printou requires macOS 26 (Tahoe) or later. This Mac runs $(sw_vers -productVersion)."

# Follow /releases/latest to /tag/vX.Y.Z to avoid GitHub API rate limits.
if [ -n "${PRINTOU_VERSION:-}" ]; then
  VERSION="${PRINTOU_VERSION#v}"
else
  FINAL_URL="$(curl -fsSL --retry 3 -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest")" \
    || fail "Could not check the latest version."
  VERSION="${FINAL_URL##*/v}"
fi
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Could not determine a valid version."

if [ -e "$APP" ] || [ -L "$APP" ]; then
  is_printou "$APP" || fail "Another item already exists at $APP. It was left untouched."
  CURRENT="$(version "$APP" || true)"
  # An explicit version allows reinstalling or downgrading.
  if [ -z "${PRINTOU_VERSION:-}" ] && [[ "$CURRENT" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] &&
     [ "$(printf '%s\n' "$CURRENT" "$VERSION" | sort -V | tail -n 1)" = "$CURRENT" ] &&
     [ -x "$APP/Contents/MacOS/Printou" ] && codesign --verify --strict "$APP" 2>/dev/null; then
    info "Printou $CURRENT is up to date at $APP (latest release: $VERSION)."
    exit 0
  fi
  info "Updating Printou${CURRENT:+ $CURRENT} to $VERSION in ${DEST}…"
else
  info "Installing Printou $VERSION in ${DEST}…"
fi

DMG="Printou-$VERSION.dmg"
BASE="https://github.com/$REPO/releases/download/v$VERSION"
TMP="$(mktemp -d)"
MP="$TMP/mount"
STAGE=""
SUDO=""
mkdir -p "$MP"

cleanup() {
  if [ -n "$STAGE" ]; then
    if [ ! -e "$APP" ] && $SUDO test -d "$STAGE/previous.app"; then
      $SUDO mv "$STAGE/previous.app" "$APP" || fail "Recover the previous app from $STAGE/previous.app"
    fi
    $SUDO rm -rf "$STAGE"
  fi
  hdiutil detach "$MP" -quiet -force 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

info "Downloading Printou ${VERSION}…"
curl -fL --retry 3 --progress-bar -o "$TMP/$DMG" "$BASE/$DMG" || fail "Could not download $BASE/$DMG"

info "Verifying the SHA-256 checksum…"
curl -fsSL --retry 3 -o "$TMP/$DMG.sha256" "$BASE/$DMG.sha256" || fail "Could not download the SHA-256 checksum for version $VERSION."
EXPECTED="$(awk 'NR == 1 {print $1}' "$TMP/$DMG.sha256")"
ACTUAL="$(shasum -a 256 "$TMP/$DMG" | awk '{print $1}')"
[ "$EXPECTED" = "$ACTUAL" ] || fail "SHA-256 mismatch (expected $EXPECTED, got $ACTUAL)."

info "Mounting the disk image…"
hdiutil attach "$TMP/$DMG" -nobrowse -readonly -quiet -mountpoint "$MP" || fail "Could not mount the DMG."
is_printou "$MP/Printou.app" || fail "The DMG does not contain Printou.app."
[ "$(version "$MP/Printou.app")" = "$VERSION" ] \
  || fail "The app in the DMG does not match version $VERSION."

# Replace the existing app only after copying and verifying the new one on the same volume.
mkdir -p "$DEST"
[ -w "$DEST" ] || SUDO="sudo"
STAGE="$($SUDO mktemp -d "$DEST/.printou.XXXXXX")"
# Copying FinderInfo from the HFS+ disk would break strict signature verification.
$SUDO /bin/cp -RX "$MP/Printou.app" "$STAGE/Printou.app"
$SUDO codesign --verify --strict "$STAGE/Printou.app" || fail "Invalid app signature."
$SUDO xattr -dr com.apple.quarantine "$STAGE/Printou.app" 2>/dev/null || true

if [ -d "$APP" ] && pgrep -x Printou >/dev/null 2>&1; then
  info "Quitting Printou…"
  osascript -e 'tell application "Printou" to quit' >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Printou >/dev/null 2>&1 || break; sleep 0.5; done
  if pgrep -x Printou >/dev/null 2>&1; then
    fail "Quit Printou and run the command again."
  fi
fi

# Read from the mounted image. Only root can access the staging directory under sudo.
# Ad hoc signatures use an implicit requirement prefixed with a hash.
requirement() { codesign -d -r- "$1" 2>&1 | sed -n 's/^#* *designated => //p' || true; }
HAD_APP=0
OLD_REQUIREMENT=""
if [ -d "$APP" ]; then
  HAD_APP=1
  OLD_REQUIREMENT="$(requirement "$APP")"
fi
NEW_REQUIREMENT="$(requirement "$MP/Printou.app")"

if [ -d "$APP" ]; then
  $SUDO mv "$APP" "$STAGE/previous.app"
fi
$SUDO mv "$STAGE/Printou.app" "$APP"

if [ "$HAD_APP" = 1 ] && { [ -z "$OLD_REQUIREMENT" ] || [ "$OLD_REQUIREMENT" != "$NEW_REQUIREMENT" ]; }; then
  info "Printou’s signature changed. macOS will ask for permissions again one last time."
  if ! tccutil reset All app.printou.Printou; then
    info "Remove old Printou permissions in System Settings › Privacy & Security."
  fi
fi

info "Installed Printou $VERSION at $APP"
open "$APP"
