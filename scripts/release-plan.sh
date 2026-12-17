#!/usr/bin/env bash
# Decide se um commit precisa de uma release nova no GitHub.
# Uso:
#   scripts/release-plan.sh <ref>          push na main: publish=true quando a versão ainda não tem tag
#   scripts/release-plan.sh <ref> <base>   pull request: falha quando o DMG muda e a versão já tem
#                                          release (RELEASE_PLAN_NO_RELEASE=1, posto pelo label
#                                          "no-release", troca a falha por aviso)
# Imprime linhas chave=valor (version, tag, publish) e as acrescenta em $GITHUB_OUTPUT, se existir.
set -euo pipefail
cd "$(dirname "$0")/.."

# Caminhos cuja mudança altera o DMG publicado (ou o instalador anexado à release).
APP_PATHS=(Sources Resources Package.swift Package.resolved scripts/build.sh scripts/make-dmg.sh
           scripts/make-icon.swift scripts/dmg scripts/install.sh)

fail() { echo "::error::$*" >&2; exit 1; }
emit() {
    echo "$1"
    if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "$1" >> "$GITHUB_OUTPUT"; fi
}
has_tag() { git rev-parse --verify --quiet "refs/tags/$1" >/dev/null; }
touches_app() { ! git diff --quiet "$1" "$2" -- "${APP_PATHS[@]}"; }

[ $# -ge 1 ] && [ $# -le 2 ] || fail "uso: scripts/release-plan.sh <ref> [<base>]"
head=$1
base=${2:-}

version=$(git show "$head:Resources/Info.plist" | plutil -extract CFBundleShortVersionString raw -o - - 2>/dev/null) \
    || fail "CFBundleShortVersionString não encontrado em Resources/Info.plist."
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || fail "Versão inválida no Info.plist: $version"
tag="v$version"
emit "version=$version"
emit "tag=$tag"

if [ -n "$base" ]; then
    merge_base=$(git merge-base "$base" "$head")
    if touches_app "$merge_base" "$head" && has_tag "$tag"; then
        message="Esta mudança altera o DMG, mas a versão $version já tem a release $tag."
        if [ "${RELEASE_PLAN_NO_RELEASE:-}" = 1 ]; then
            echo "::warning::$message Liberado pelo label no-release."
        else
            fail "$message Suba CFBundleShortVersionString e CFBundleVersion no Resources/Info.plist neste pull request, ou ponha o label no-release se o conteúdo do DMG não muda."
        fi
    fi
    emit "publish=false"
elif has_tag "$tag"; then
    # Quem exige a versão nova é o pull request; aqui é só um lembrete (ex.: depois do label no-release).
    if touches_app "$tag" "$head"; then
        echo "::warning::Arquivos do app mudaram depois de $tag sem versão nova; nada é publicado."
    fi
    emit "publish=false"
else
    emit "publish=true"
fi
