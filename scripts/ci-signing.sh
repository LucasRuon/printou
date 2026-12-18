#!/usr/bin/env bash
# Load the Printou signing certificate from GitHub secrets.
#   scripts/ci-signing.sh import publicacao   require the certificate for publication
#   scripts/ci-signing.sh import pr           allow an ad hoc test DMG if no secret is set
#   scripts/ci-signing.sh cleanup             delete the temporary keychain at job end
#
# Import PRINTOU_SIGN_P12 (base64) using PRINTOU_SIGN_P12_PASSWORD into a temporary
# keychain in RUNNER_TEMP or TMPDIR. Export PRINTOU_SIGN_IDENTITY (the Printou SHA-1)
# and PRINTOU_SIGN_KEYCHAIN for scripts/build.sh via GITHUB_ENV and stdout.
# Invalid credentials fail in both modes. Keep the user keychain search list intact
# by passing --keychain to codesign.
set -euo pipefail

BASE="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
STATE="${BASE%/}/printou-signing"
KEYCHAIN="$STATE/printou-signing.keychain-db"
LIST_BEFORE="$STATE/keychains-antes.txt"

emit() {
    if [ -n "${GITHUB_ENV:-}" ]; then echo "$1" >> "$GITHUB_ENV"; fi
    echo "$1"
}

user_keychains() { security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//'; }

restore_keychains() {
    [ -f "$LIST_BEFORE" ] || return 0
    [ "$(user_keychains)" = "$(cat "$LIST_BEFORE")" ] && return 0
    local list=() k
    while IFS= read -r k; do [ -n "$k" ] && list+=("$k"); done < "$LIST_BEFORE"
    security list-keychains -d user -s ${list[@]+"${list[@]}"}
}

cleanup() {
    if [ -e "$KEYCHAIN" ]; then
        security delete-keychain "$KEYCHAIN" 2>/dev/null || rm -f "$KEYCHAIN"
    fi
    restore_keychains
    rm -rf "$STATE"
    echo "Deleted temporary signing keychain."
}

fail_missing() {
    echo "::error::Missing signing certificate. $1 Releases require the Printou certificate. Run scripts/make-signing-cert.sh and set PRINTOU_SIGN_P12 and PRINTOU_SIGN_P12_PASSWORD."
    exit 1
}

import() {
    local mode="${1:-}"
    case "$mode" in
        publicacao | pr) ;;
        *) echo "usage: scripts/ci-signing.sh import publicacao|pr" >&2; exit 2 ;;
    esac

    if [ -z "${PRINTOU_SIGN_P12:-}" ]; then
        if [ "$mode" = publicacao ]; then fail_missing "PRINTOU_SIGN_P12 is unset."; fi
        echo "::warning::PRINTOU_SIGN_P12 is unset. Using ad hoc signing for this test DMG. macOS permissions will not persist."
        emit "PRINTOU_SIGN_IDENTITY=-"
        return 0
    fi

    [ ! -e "$STATE" ] || cleanup >/dev/null
    mkdir -p "$STATE"
    chmod 700 "$STATE"
    user_keychains > "$LIST_BEFORE"

    local p12="$STATE/printou.p12" pass
    pass="$(openssl rand -hex 24)"
    if ! printf '%s' "$PRINTOU_SIGN_P12" | tr -d ' \r\n' | base64 --decode > "$p12" 2>/dev/null || [ ! -s "$p12" ]; then
        cleanup >/dev/null
        fail_missing "PRINTOU_SIGN_P12 is not valid base64."
    fi

    security create-keychain -p "$pass" "$KEYCHAIN"
    restore_keychains # create-keychain may add the new keychain to the user search list.
    security set-keychain-settings "$KEYCHAIN" # Disable automatic locking during the build.
    security unlock-keychain -p "$pass" "$KEYCHAIN"

    if ! security import "$p12" -k "$KEYCHAIN" -f pkcs12 -P "${PRINTOU_SIGN_P12_PASSWORD:-}" -T /usr/bin/codesign >/dev/null 2>&1; then
        cleanup >/dev/null
        fail_missing "Import failed. Check PRINTOU_SIGN_P12 and PRINTOU_SIGN_P12_PASSWORD."
    fi
    rm -f "$p12"
    # Let codesign access the key without prompting.
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$KEYCHAIN" >/dev/null 2>&1 || true

    local sha1
    sha1="$(security find-identity -p codesigning "$KEYCHAIN" |
        awk -F'"' '$2 == "Printou" {split($1, f, " "); print f[2]; exit}')"
    if [ -z "$sha1" ]; then
        cleanup >/dev/null
        fail_missing "PRINTOU_SIGN_P12 contains no \"Printou\" signing identity."
    fi

    echo "Imported the Printou certificate (SHA-1 $sha1) into $KEYCHAIN."
    emit "PRINTOU_SIGN_IDENTITY=$sha1"
    emit "PRINTOU_SIGN_KEYCHAIN=$KEYCHAIN"
}

case "${1:-}" in
    import) import "${2:-}" ;;
    cleanup) cleanup ;;
    *) echo "usage: scripts/ci-signing.sh import publicacao|pr | cleanup" >&2; exit 2 ;;
esac
