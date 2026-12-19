#!/usr/bin/env bash
# Create the self-signed Printou certificate once for local and release builds.
#   ./scripts/make-signing-cert.sh [folder]   defaults to ~/Documents/Printou-assinatura
#   PRINTOU_KEYCHAIN=<file>                  defaults to the login keychain
#
# Generate a 2048-bit RSA key and a 20-year code signing certificate with CN=Printou.
# Write printou-assinatura.p12 and printou-assinatura-senha.txt with mode 600 first,
# then import the saved .p12 into the keychain and grant /usr/bin/codesign access.
# Never overwrite either file, and never write them inside the repository.
# Print the SHA-1 and commands to set the GitHub secrets PRINTOU_SIGN_P12 (base64)
# and PRINTOU_SIGN_P12_PASSWORD.
#
# Exit codes: 0 for success, 1 if a Printou certificate already exists in the
# keychain, 2 for usage, export or import errors.
#
# Back up both files off this Mac. Keep the private key out of the repository.
# macOS ties Screen Recording, Microphone, Camera and Accessibility permissions
# to the certificate. Replacing it means everyone must grant permissions again.
#
# Self-signed certificates work with codesign without an explicit trust setting.
# security find-identity -v hides them, while omitting -v shows CSSMERR_TP_NOT_TRUSTED.
# If macOS prompts on first use, choose "Always Allow" for codesign.
set -euo pipefail

OPENSSL=/usr/bin/openssl # System LibreSSL generates a .p12 compatible with security import.
NAME=Printou
DAYS=7300
REPO="$(cd "$(dirname "$0")/.." && pwd -P)"
OUT="${1:-$HOME/Documents/Printou-assinatura}"

die() { echo "ERROR: $*" >&2; exit 2; }

login_keychain() {
    local kc
    kc="$(security login-keychain 2>/dev/null | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//' | head -n 1)"
    echo "${kc:-$HOME/Library/Keychains/login.keychain-db}"
}
KEYCHAIN="${PRINTOU_KEYCHAIN:-$(login_keychain)}"

# SHA-1 of each certificate whose common name is exactly "Printou".
printou_sha1s() {
    local tmp pem
    tmp="$(mktemp -d)"
    security find-certificate -a -c "$NAME" -p "$KEYCHAIN" 2>/dev/null |
        awk -v dir="$tmp" '/-----BEGIN CERTIFICATE-----/{n++} n{print > (dir "/" n ".pem")}' || true
    for pem in "$tmp"/*.pem; do
        [ -f "$pem" ] || continue
        if "$OPENSSL" x509 -in "$pem" -noout -subject -nameopt RFC2253 2>/dev/null |
            sed 's/^subject= *//' | tr ',' '\n' | grep -qx "CN=$NAME"; then
            "$OPENSSL" x509 -in "$pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g'
        fi
    done
    rm -rf "$tmp"
}

existing="$(printou_sha1s)"
if [ -n "$existing" ]; then
    echo "A \"$NAME\" certificate already exists in $KEYCHAIN (SHA-1 $(echo "$existing" | head -n 1)). Skipping creation." >&2
    echo "Use the saved .p12 to sign on another Mac or in CI." >&2
    exit 1
fi

# Resolve the output folder even if it does not exist yet.
abs_path() {
    local p="$1" rest=""
    case "$p" in /*) ;; *) p="$PWD/$p" ;; esac
    while [ ! -d "$p" ]; do
        rest="/$(basename "$p")$rest"
        p="$(dirname "$p")"
    done
    echo "$(cd "$p" && pwd -P)$rest"
}
OUT_ABS="$(abs_path "$OUT")"
# Compare paths ignoring case on default APFS volumes.
lowercase() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
case "$(lowercase "$OUT_ABS")/" in
    "$(lowercase "$REPO")"/*) die "Output folder $OUT_ABS is inside the repository. Choose an external folder." ;;
esac
P12="$OUT_ABS/printou-assinatura.p12"
PASSFILE="$OUT_ABS/printou-assinatura-senha.txt"
[ ! -e "$P12" ] || die "$P12 already exists. Move your saved key or choose another folder."
[ ! -e "$PASSFILE" ] || die "$PASSFILE already exists. Move it with its .p12 or choose another folder."

umask 077
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -sha256 -days "$DAYS" -config "$WORK/cert.cnf" \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" >/dev/null 2>&1 || die "OpenSSL could not generate the certificate."
"$OPENSSL" rand -base64 24 | tr -d '\n/+=' > "$WORK/senha"
"$OPENSSL" pkcs12 -export -name "$NAME" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -out "$WORK/printou-assinatura.p12" -passout "file:$WORK/senha" || die "OpenSSL could not generate the .p12."

# Save the key first: if anything below fails, the .p12 and its password are already safe.
mkdir -p "$OUT_ABS" || die "Could not create $OUT_ABS."
# Re-check the physical folder now that it exists ("..", symlinks): the key must never land in the repository.
OUT_REAL="$(cd "$OUT_ABS" && pwd -P)"
case "$(lowercase "$OUT_REAL")/" in
    "$(lowercase "$REPO")"/*) die "Output folder $OUT_REAL is inside the repository. Choose an external folder." ;;
esac
P12="$OUT_REAL/printou-assinatura.p12"
PASSFILE="$OUT_REAL/printou-assinatura-senha.txt"
for f in "$P12" "$PASSFILE"; do
    # -L also catches dangling symlinks, which could point the copy somewhere else.
    if [ -e "$f" ] || [ -L "$f" ]; then die "$f already exists. Move it or choose another folder."; fi
done
if ! { cp "$WORK/printou-assinatura.p12" "$P12" && cp "$WORK/senha" "$PASSFILE" && chmod 600 "$P12" "$PASSFILE"; }; then
    # Neither path existed before (checked above), so these are this run's partial copies. Nothing was imported yet.
    rm -f "$P12" "$PASSFILE"
    die "Could not save the key in $OUT_REAL. Removed the partial files and imported nothing; free some space or choose another folder."
fi

security import "$P12" -k "$KEYCHAIN" -f pkcs12 -P "$(cat "$PASSFILE")" \
    -T /usr/bin/codesign >/dev/null || die "Could not import the certificate into $KEYCHAIN. The key is saved in $P12."

SHA1="$("$OPENSSL" x509 -in "$WORK/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
security find-identity -p codesigning "$KEYCHAIN" | grep -q "$SHA1" \
    || die "Import succeeded but codesign cannot find the identity in $KEYCHAIN."

cat <<EOF
Created the "$NAME" certificate in $KEYCHAIN.
  SHA-1: $SHA1
  Designated requirement: identifier "app.printou.Printou" and certificate leaf = H"$(echo "$SHA1" | tr 'A-F' 'a-f')"
  .p12:  $P12
  Password file: $PASSFILE

Back up both files off this Mac. Losing the key means users must grant permissions again.

Run these commands from the repository to set the GitHub secrets.
  base64 -i "$P12" | gh secret set PRINTOU_SIGN_P12
  gh secret set PRINTOU_SIGN_P12_PASSWORD < "$PASSFILE"
EOF
