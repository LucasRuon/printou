#!/usr/bin/env bash
# Testa o plano e as notas da release num repositório temporário, sem rede.
# Uso: bash Tests/release-tests.sh
set -euo pipefail
cd "$(dirname "$0")/.."
here=$PWD
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
failures=0

check() { # check <rótulo> <comando...>
    local label=$1
    shift
    if "$@" >/dev/null 2>&1; then echo "✅ release: $label"; else echo "❌ release: $label"; failures=$((failures + 1)); fi
}
fails() { ! "$@"; }

repo="$root/repo"
mkdir -p "$repo/scripts" "$repo/Resources" "$repo/Sources" "$repo/docs"
cp scripts/release-plan.sh "$repo/scripts/"
git -C "$repo" init -q -b main
git -C "$repo" config user.name teste
git -C "$repo" config user.email teste@example.invalid
set_version() {
    cat > "$repo/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>CFBundleShortVersionString</key>
	<string>$1</string>
</dict></plist>
PLIST
}
commit() { git -C "$repo" add -A && git -C "$repo" commit -qm "$1"; }
plan() { "$repo/scripts/release-plan.sh" "$@"; }

set_version 1.0.0
echo app > "$repo/Sources/main.swift"
commit "primeiro"
check "versão nova publica" grep -qx "publish=true" <(plan HEAD)
check "plano imprime a tag" grep -qx "tag=v1.0.0" <(plan HEAD)

git -C "$repo" tag v1.0.0
check "versão já publicada não publica de novo" grep -qx "publish=false" <(plan HEAD)

echo site > "$repo/docs/index.md"
commit "só docs"
check "mudança só em docs passa" grep -qx "publish=false" <(plan HEAD)

git -C "$repo" switch -qc feature
echo mudou > "$repo/Sources/main.swift"
commit "mudança no app"
check "PR que muda o app sem versão nova falha" fails plan HEAD main
check "label no-release libera o PR" env RELEASE_PLAN_NO_RELEASE=1 "$repo/scripts/release-plan.sh" HEAD main
check "falha do PR explica o que subir" grep -qF "Suba CFBundleShortVersionString" <(plan HEAD main 2>&1 || true)
check "push sem versão nova só avisa" grep -qx "publish=false" <(plan HEAD)
check "push sem versão nova imprime o aviso" grep -qF "::warning::Arquivos do app mudaram depois de v1.0.0" <(plan HEAD)
set_version 1.1.0
commit "versão"
check "PR com versão nova passa" grep -qx "publish=false" <(plan HEAD main)
check "push com versão nova publica" grep -qx "publish=true" <(plan HEAD)

set_version abc
commit "versão inválida"
check "versão inválida falha" fails plan HEAD

GITHUB_OUTPUT="$root/output" plan HEAD~1 >/dev/null
check "saídas vão para GITHUB_OUTPUT" grep -qx "version=1.1.0" "$root/output"

notes=$(python3 -I -B - "$here/scripts/release-notes.py" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("notes", sys.argv[1])
notes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notes)
body = "## Objetivo\nx\n\n## Notas da release\n- Captura mais rápida\n- Corrige o zoom (#7)\n\n## Verificação\n- testes\n"
pulls = [{"number": 7, "title": "Captura", "body": body},
         {"number": 8, "title": "Só docs", "body": "## Objetivo\nREADME"}]
print(notes.compose("o/r", "v1.2.0", "abc", "v1.1.0", pulls))
print("ASSUNTOS", notes.PR_SUBJECT.search("Merge pull request #12 from o/b").group(1),
      notes.PR_SUBJECT.search("Corrige (#13)").group(2))
print("TITULOS", "- Só docs (#8)" in notes.compose("o/r", "v1.2.0", "abc", None, pulls[1:]))
PY
)
check "notas levam os itens com o número do PR" grep -qxF -- "- Captura mais rápida (#7)" <<<"$notes"
check "notas não repetem número já citado" grep -qxF -- "- Corrige o zoom (#7)" <<<"$notes"
check "notas param na seção seguinte" fails grep -qF "testes" <<<"$notes"
check "notas deixam de fora PR sem a seção" fails grep -qF "Só docs" <<<"$notes"
check "notas apontam o install.sh da tag" grep -qF "releases/download/v1.2.0/install.sh" <<<"$notes"
check "notas levam o hash" grep -qF 'SHA-256 do `Printou-1.2.0.dmg`: `abc`' <<<"$notes"
check "notas leem merge e squash" grep -qx "ASSUNTOS 12 13" <<<"$notes"
check "sem seção, notas listam os títulos" grep -qx "TITULOS True" <<<"$notes"

# Assinatura, instalador e README: cada arquivo roda sozinho e imprime as mesmas linhas "release:".
for suite in signing install docs; do
    bash "$here/Tests/$suite-tests.sh" || failures=$((failures + 1))
done

[ "$failures" -eq 0 ]
