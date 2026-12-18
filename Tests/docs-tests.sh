#!/usr/bin/env bash
# Check the permissions and signing instructions in both READMEs offline.
# Usage: bash Tests/docs-tests.sh
set -euo pipefail
cd "$(dirname "$0")/.."
failures=0

check() {
    local label=$1
    shift
    if "$@" >/dev/null 2>&1; then echo "✅ release: $label"; else echo "❌ release: $label"; failures=$((failures + 1)); fi
}

section() { awk -v t="$2" '/^## /{on = ($0 == "## " t)} on' "$1"; }

# Both installation and limitations explain persistence and the one-time reset.
explains_persistence() {
    local text
    text=$(section "$1" "$2")
    grep -qiE 'permiss[^.]*persist|persist[^.]*permiss' <<<"$text" &&
        grep -qiE "$3" <<<"$text"
}

persist_in_install_and_limits() {
    explains_persistence README.md "Installation and updates" "one last time" &&
        explains_persistence README.md "Limitations" "one last time" &&
        explains_persistence README.pt-BR.md $'Instala\xc3\xa7\xc3\xa3o e atualiza\xc3\xa7\xc3\xa3o' $'uma \xc3\xbaltima vez' &&
        explains_persistence README.pt-BR.md $'Limita\xc3\xa7\xc3\xb5es' $'uma \xc3\xbaltima vez'
}

# Only local builds without a signing certificate can fall back to ad-hoc signing.
no_adhoc_release() {
    ! sed 's/\. /.\n/g' README.md README.pt-BR.md | grep -iE 'ad-hoc' | grep -iE 'release|dmg|install|instalador|instala.'
}

build_cert_documented() {
    local text
    text=$(section "$1" "$2")
    grep -qF '"Printou"' <<<"$text" && grep -qF 'scripts/make-signing-cert.sh' <<<"$text"
}

check "READMEs explain permission persistence" persist_in_install_and_limits
check "READMEs do not describe releases as ad-hoc" no_adhoc_release
check "English README documents the local signing certificate" build_cert_documented README.md "Build"
check "Portuguese README documents the local signing certificate" build_cert_documented README.pt-BR.md "Compilar"

[ "$failures" -eq 0 ]
