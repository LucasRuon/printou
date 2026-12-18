#!/usr/bin/env bash
# Testa o README sobre permissões e assinatura, sem rede.
# Uso: bash Tests/docs-tests.sh
set -euo pipefail
cd "$(dirname "$0")/.."
failures=0

check() { # check <rótulo> <comando...>
    local label=$1
    shift
    if "$@" >/dev/null 2>&1; then echo "✅ release: $label"; else echo "❌ release: $label"; failures=$((failures + 1)); fi
}

# Texto de uma seção "## <título>" do README, até o próximo "## ".
section() { awk -v t="$1" '/^## /{on = ($0 == "## " t)} on' README.md; }

# A seção diz que as permissões persistem e que a primeira versão com o certificado novo pede tudo uma última vez.
explains_persist() {
    local text
    text=$(section "$1")
    grep -qiE 'permiss[^.]*persist|persist[^.]*permiss' <<<"$text" &&
        grep -qiE 'uma última vez' <<<"$text"
}
persist_in_install_and_limits() {
    explains_persist "Instalação e atualização" && explains_persist "Limitações"
}

# Nenhuma frase que fale de release, DMG ou instalador pode dizer "ad-hoc"; o fallback do build local sem certificado pode.
no_adhoc_release() {
    ! sed 's/\. /.\n/g' README.md | grep -iE 'ad-hoc' | grep -iE 'release|dmg|instalador|instala[cç]'
}

# A seção de build cita o certificado "Printou" e o script que o cria.
build_cert_documented() {
    local text
    text=$(section "Compilar")
    grep -qF '"Printou"' <<<"$text" && grep -qF 'scripts/make-signing-cert.sh' <<<"$text"
}

check "README explica que as permissões persistem" persist_in_install_and_limits
check "README não fala mais em release ad-hoc" no_adhoc_release
check "README explica o certificado do build local" build_cert_documented

[ "$failures" -eq 0 ]
