#!/usr/bin/env bash
# Prepara a assinatura do Printou no CI com o certificado "Printou" guardado nos segredos do GitHub.
#   scripts/ci-signing.sh import publicacao   a release vai ser publicada: sem certificado, falha
#   scripts/ci-signing.sh import pr           não publica (pull request, push sem versão nova): sem
#                                             PRINTOU_SIGN_P12, o DMG de teste sai ad-hoc, com aviso
#   scripts/ci-signing.sh cleanup             apaga o keychain temporário (rodar sempre, no fim do job)
#
# Lê PRINTOU_SIGN_P12 (o .p12 em base64) e PRINTOU_SIGN_P12_PASSWORD. Com eles, cria um keychain
# temporário em $RUNNER_TEMP (ou $TMPDIR), importa o certificado e escreve em $GITHUB_ENV (ou imprime,
# fora do Actions) PRINTOU_SIGN_IDENTITY (o SHA-1 do "Printou") e PRINTOU_SIGN_KEYCHAIN, que o
# scripts/build.sh usa. Um p12 presente que não importa falha nos dois modos; só a ausência é tolerada no pr.
# A lista de keychains do usuário não muda: o codesign recebe o keychain por --keychain.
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
    echo "Keychain temporário de assinatura apagado."
}

fail_missing() {
    echo "::error::Falta o certificado de assinatura: $1 Uma publicação não sai sem o certificado Printou (segredos PRINTOU_SIGN_P12 e PRINTOU_SIGN_P12_PASSWORD; crie com scripts/make-signing-cert.sh)."
    exit 1
}

import() {
    local mode="${1:-}"
    case "$mode" in
        publicacao | pr) ;;
        *) echo "uso: scripts/ci-signing.sh import publicacao|pr" >&2; exit 2 ;;
    esac

    if [ -z "${PRINTOU_SIGN_P12:-}" ]; then
        if [ "$mode" = publicacao ]; then fail_missing "o segredo PRINTOU_SIGN_P12 está ausente."; fi
        echo "::warning::Sem o segredo PRINTOU_SIGN_P12 (pull request de fork?): o DMG de teste sai assinado ad-hoc, e as permissões do macOS não persistem com ele."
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
        fail_missing "o PRINTOU_SIGN_P12 não é um base64 válido."
    fi

    security create-keychain -p "$pass" "$KEYCHAIN"
    restore_keychains # create-keychain pode acrescentar o keychain novo à lista do usuário.
    security set-keychain-settings "$KEYCHAIN" # sem bloqueio automático durante o build
    security unlock-keychain -p "$pass" "$KEYCHAIN"

    if ! security import "$p12" -k "$KEYCHAIN" -f pkcs12 -P "${PRINTOU_SIGN_P12_PASSWORD:-}" -T /usr/bin/codesign >/dev/null 2>&1; then
        cleanup >/dev/null
        fail_missing "o PRINTOU_SIGN_P12 não importou (arquivo ou senha PRINTOU_SIGN_P12_PASSWORD errados)."
    fi
    rm -f "$p12"
    # Deixa o codesign usar a chave sem diálogo.
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$KEYCHAIN" >/dev/null 2>&1 || true

    local sha1
    sha1="$(security find-identity -p codesigning "$KEYCHAIN" |
        awk -F'"' '$2 == "Printou" {split($1, f, " "); print f[2]; exit}')"
    if [ -z "$sha1" ]; then
        cleanup >/dev/null
        fail_missing "o PRINTOU_SIGN_P12 importou, mas não tem a identidade de assinatura \"Printou\"."
    fi

    echo "Certificado Printou importado (SHA-1 $sha1) em $KEYCHAIN."
    emit "PRINTOU_SIGN_IDENTITY=$sha1"
    emit "PRINTOU_SIGN_KEYCHAIN=$KEYCHAIN"
}

case "${1:-}" in
    import) import "${2:-}" ;;
    cleanup) cleanup ;;
    *) echo "uso: scripts/ci-signing.sh import publicacao|pr | cleanup" >&2; exit 2 ;;
esac
