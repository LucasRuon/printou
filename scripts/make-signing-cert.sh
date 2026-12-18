#!/usr/bin/env bash
# Cria, uma vez, o certificado autoassinado "Printou" que assina toda release e todo build local.
#   ./scripts/make-signing-cert.sh [pasta]   pasta de saída (padrão: ~/Documents/Printou-assinatura)
#   PRINTOU_KEYCHAIN=<arquivo>               keychain de destino (padrão: o Keychain de login)
#
# O que faz: gera uma chave RSA 2048 e um certificado de assinatura de código com nome comum "Printou",
# válido por 20 anos; importa os dois no keychain, liberando o /usr/bin/codesign; grava na pasta
# printou-assinatura.p12 e printou-assinatura-senha.txt (chmod 600); imprime o SHA-1 e os comandos
# `gh secret set` dos segredos PRINTOU_SIGN_P12 (o .p12 em base64) e PRINTOU_SIGN_P12_PASSWORD.
#
# Saída: 0 ao criar; 1 se o keychain já tem um certificado "Printou" (nada é criado nem mexido);
# 2 em erro de uso (pasta dentro do repositório, .p12 já existente na pasta, falha do openssl/security).
#
# IMPORTANTE: guarde uma cópia do .p12 e da senha fora deste Mac. A chave privada nunca vai para o
# repositório. O macOS liga as permissões do Printou (Gravação de Tela, Microfone, Câmera,
# Acessibilidade...) a este certificado: se a chave for perdida ou trocada, o novo certificado gera
# outro requisito de assinatura e todo mundo precisa dar as permissões de novo, uma vez.
#
# O certificado é autoassinado e não precisa ser marcado como confiável: o codesign assina com ele
# assim mesmo (o `security find-identity -v` o esconde, porque filtra os não confiáveis; sem o -v ele
# aparece com CSSMERR_TP_NOT_TRUSTED). Na primeira assinatura o macOS pode perguntar se o codesign pode
# usar a chave; responda "Sempre Permitir".
set -euo pipefail

OPENSSL=/usr/bin/openssl # LibreSSL do sistema: gera um .p12 que o `security import` aceita.
NAME=Printou
DAYS=7300
REPO="$(cd "$(dirname "$0")/.." && pwd -P)"
OUT="${1:-$HOME/Documents/Printou-assinatura}"

die() { echo "ERRO: $*" >&2; exit 2; }

login_keychain() {
    local kc
    kc="$(security login-keychain 2>/dev/null | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//' | head -n 1)"
    echo "${kc:-$HOME/Library/Keychains/login.keychain-db}"
}
KEYCHAIN="${PRINTOU_KEYCHAIN:-$(login_keychain)}"

# SHA-1 de cada certificado do keychain cujo nome comum é exatamente "Printou".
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
    echo "Já existe um certificado \"$NAME\" em $KEYCHAIN (SHA-1 $(echo "$existing" | head -n 1)); nada foi criado." >&2
    echo "Para assinar em outro Mac ou no CI, use o .p12 que você guardou." >&2
    exit 1
fi

# Caminho absoluto da pasta de saída, mesmo que ela ainda não exista.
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
# Sem diferenciar maiúsculas: no APFS padrão, /Users/x/developer/printou é a mesma pasta que /Users/x/Developer/printou.
minusculas() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
case "$(minusculas "$OUT_ABS")/" in
    "$(minusculas "$REPO")"/*) die "a pasta de saída ($OUT_ABS) fica dentro do repositório; escolha uma pasta fora dele." ;;
esac
P12="$OUT_ABS/printou-assinatura.p12"
PASSFILE="$OUT_ABS/printou-assinatura-senha.txt"
[ ! -e "$P12" ] || die "$P12 já existe; não sobrescrevo uma chave guardada. Mova-o ou escolha outra pasta."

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
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" >/dev/null 2>&1 || die "o openssl não gerou o certificado."
"$OPENSSL" rand -base64 24 | tr -d '\n/+=' > "$WORK/senha"
"$OPENSSL" pkcs12 -export -name "$NAME" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -out "$WORK/printou-assinatura.p12" -passout "file:$WORK/senha" || die "o openssl não gerou o .p12."

security import "$WORK/printou-assinatura.p12" -k "$KEYCHAIN" -f pkcs12 -P "$(cat "$WORK/senha")" \
    -T /usr/bin/codesign >/dev/null || die "o security não importou o certificado em $KEYCHAIN."

mkdir -p "$OUT_ABS"
cp "$WORK/printou-assinatura.p12" "$P12"
cp "$WORK/senha" "$PASSFILE"
chmod 600 "$P12" "$PASSFILE"

SHA1="$("$OPENSSL" x509 -in "$WORK/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
security find-identity -p codesigning "$KEYCHAIN" | grep -q "$SHA1" \
    || die "o certificado foi importado, mas o codesign não o enxerga como identidade em $KEYCHAIN."

cat <<EOF
Certificado "$NAME" criado em $KEYCHAIN.
  SHA-1: $SHA1
  Requisito dos apps assinados: identifier "app.printou.Printou" and certificate leaf = H"$(echo "$SHA1" | tr 'A-F' 'a-f')"
  .p12:  $P12
  senha: $PASSFILE

Guarde uma cópia dos dois arquivos fora deste Mac: perder a chave obriga a dar as permissões de novo.

Segredos do GitHub (rode na pasta do repositório):
  base64 -i "$P12" | gh secret set PRINTOU_SIGN_P12
  gh secret set PRINTOU_SIGN_P12_PASSWORD < "$PASSFILE"
EOF
