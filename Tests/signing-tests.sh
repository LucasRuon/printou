#!/usr/bin/env bash
# Testa a assinatura com o certificado "Printou": make-signing-cert.sh, a escolha de identidade do build.sh,
# o ci-signing.sh e a fiação do release.yml. Sem rede e sem compilar Swift.
# Nunca toca no Keychain de login: os certificados nascem em keychains temporários, apagados no fim, e a
# lista de keychains do usuário volta a ser a de antes.
# Uso: bash Tests/signing-tests.sh
set -euo pipefail
cd "$(dirname "$0")/.."
here=$PWD
root=$(mktemp -d)
keychains_before=$(security list-keychains -d user)

restore_keychains() {
    [ "$(security list-keychains -d user)" = "$keychains_before" ] && return 0
    local list=() k
    while IFS= read -r k; do
        k=${k#"${k%%[![:space:]]*}"}; k=${k#\"}; k=${k%\"}
        [ -n "$k" ] && list+=("$k")
    done <<<"$keychains_before"
    security list-keychains -d user -s ${list[@]+"${list[@]}"}
}
finish() {
    local kc
    for kc in "$root"/*.keychain-db "$root"/runner*/printou-signing/*.keychain-db; do
        [ -e "$kc" ] && security delete-keychain "$kc" 2>/dev/null || true
    done
    restore_keychains || true
    rm -rf "$root"
}
trap finish EXIT
failures=0

check() { # check <rótulo> <comando...>
    local label=$1
    shift
    if "$@" >/dev/null 2>&1; then echo "✅ release: $label"; else echo "❌ release: $label"; failures=$((failures + 1)); fi
}

# Nenhuma identidade do ambiente de quem roda o teste pode vazar para os casos.
unset PRINTOU_SIGN_IDENTITY PRINTOU_SIGN_KEYCHAIN PRINTOU_KEYCHAIN PRINTOU_SIGN_P12 PRINTOU_SIGN_P12_PASSWORD GITHUB_ENV

new_keychain() { # new_keychain <arquivo>
    security create-keychain -p teste "$1"
    restore_keychains # create-keychain pode acrescentar o keychain à lista do usuário
    security set-keychain-settings "$1"
    security unlock-keychain -p teste "$1"
}
printou_sha1s() { # SHA-1 dos certificados "Printou" de um keychain
    security find-certificate -a -c Printou -Z "$1" 2>/dev/null | awk '/^SHA-1 hash:/{print $3}'
}
lower() { tr 'A-F' 'a-f'; }
requirement() { codesign -d -r- "$1" 2>/dev/null; }
fake_app() { # fake_app <pasta .app> <executável de origem> <CFBundleVersion>
    mkdir -p "$1/Contents/MacOS"
    cp "$2" "$1/Contents/MacOS/Printou"
    cat > "$1/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>CFBundleIdentifier</key><string>app.printou.Printou</string>
	<key>CFBundleExecutable</key><string>Printou</string>
	<key>CFBundleVersion</key><string>$3</string>
</dict></plist>
PLIST
}

# --- make-signing-cert.sh -------------------------------------------------------------------------------
kc="$root/printou.keychain-db"
new_keychain "$kc"
out="$root/assinatura"
set +e
PRINTOU_KEYCHAIN="$kc" scripts/make-signing-cert.sh "$out" > "$root/cert1.log" 2>&1
cert_rc=$?
set -e
sha1=$(printou_sha1s "$kc" | head -n 1)
sha1_lower=$(printf '%s' "$sha1" | lower)

# Sem keychain explícito, o padrão é o de login: um dublê de `security` responde por ele (o real nem é aberto).
fakebin_login="$root/fakebin-login"
mkdir -p "$fakebin_login"
security find-certificate -a -c Printou -p "$kc" > "$root/printou.pem" 2>/dev/null || true
cat > "$fakebin_login/security" <<SH
#!/bin/bash
echo "\$*" >> "$root/security-login.log"
case "\$1" in
    login-keychain) echo '    "$root/login-falso.keychain-db"' ;;
    find-certificate) case "\$*" in *"$root/login-falso.keychain-db"*) cat "$root/printou.pem" ;; esac ;;
    *) exit 1 ;;
esac
SH
chmod +x "$fakebin_login/security"
set +e
PATH="$fakebin_login:$PATH" scripts/make-signing-cert.sh "$root/assinatura-login" > /dev/null 2>&1
login_rc=$?
empty_kc="$root/vazio.keychain-db"
new_keychain "$empty_kc"
PRINTOU_KEYCHAIN="$empty_kc" scripts/make-signing-cert.sh "$here/build/assinatura-no-repo" > /dev/null 2>&1
inrepo_rc=$?
# A mesma pasta do repositório escrita com outra caixa (o APFS padrão não diferencia).
caixa_dir="$(printf '%s' "$here" | tr '[:upper:]' '[:lower:]')/build/assinatura-caixa"
PRINTOU_KEYCHAIN="$empty_kc" scripts/make-signing-cert.sh "$caixa_dir" > /dev/null 2>&1
caixa_rc=$?
set -e

cert_created_signs() {
    [ "$cert_rc" = 0 ] || return 1
    [ -n "$sha1" ] || return 1
    [ -s "$out/printou-assinatura.p12" ] || return 1
    [ "$(stat -f %Lp "$out/printou-assinatura.p12")" = 600 ] || return 1
    [ "$(stat -f %Lp "$out/printou-assinatura-senha.txt")" = 600 ] || return 1
    grep -q "$sha1" "$root/cert1.log" || return 1
    grep -q "gh secret set PRINTOU_SIGN_P12" "$root/cert1.log" || return 1
    grep -q "gh secret set PRINTOU_SIGN_P12_PASSWORD" "$root/cert1.log" || return 1
    # A identidade serve ao codesign: um executável assinado mostra o certificado no requisito.
    cp /bin/echo "$root/exe"
    codesign --force --keychain "$kc" --sign "$sha1" "$root/exe" || return 1
    requirement "$root/exe" | grep -qF "certificate leaf = H\"$sha1_lower\"" || return 1
    # Fora do repositório: uma pasta dentro dele é recusada sem criar nada.
    [ "$inrepo_rc" != 0 ] || return 1
    [ ! -e "$here/build/assinatura-no-repo" ] || return 1
    [ -z "$(printou_sha1s "$empty_kc")" ] || return 1
    # Padrão: o keychain de login.
    [ "$login_rc" = 1 ] || return 1
    grep -q "find-certificate.*$root/login-falso.keychain-db" "$root/security-login.log" || return 1
    [ ! -e "$root/assinatura-login" ]
}
check "certificado criado assina e exporta o p12" cert_created_signs

other_case_refused() {
    [ "$caixa_rc" != 0 ] && [ ! -e "$here/build/assinatura-caixa" ] && [ -z "$(printou_sha1s "$empty_kc")" ]
}
check "pasta do repositório escrita com outra caixa é recusada" other_case_refused
rm -rf "$here/build/assinatura-caixa"

existing_not_recreated() {
    local rc=0
    PRINTOU_KEYCHAIN="$kc" scripts/make-signing-cert.sh "$root/assinatura2" || rc=$?
    [ "$rc" = 1 ] || return 1
    [ "$(printou_sha1s "$kc" | wc -l | tr -d ' ')" = 1 ] || return 1
    [ "$(printou_sha1s "$kc")" = "$sha1" ] || return 1
    [ ! -e "$root/assinatura2" ]
}
check "certificado existente não é recriado" existing_not_recreated

# --- escolha de identidade do build.sh (dublê de `security`) ---------------------------------------------
fakebin="$root/fakebin"
mkdir -p "$fakebin"
cat > "$fakebin/security" <<'SH'
#!/bin/bash
[ "$1" = find-identity ] || exit 1
valid=0
for a in "$@"; do [ "$a" = -v ] && valid=1; done
dev='  1) 1111111111111111111111111111111111111111 "Apple Development: Teste (ABCDE12345)"'
printou='  2) 2222222222222222222222222222222222222222 "Printou" (CSSMERR_TP_NOT_TRUSTED)'
echo "Policy: Code Signing"
if [ "$valid" = 0 ]; then
    echo "  Matching identities"
    case "$FAKE_IDS" in
        both) echo "$dev"; echo "$printou" ;;
        dev) echo "$dev" ;;
        parecido) echo '  2) 3333333333333333333333333333333333333333 "Printou Teste" (CSSMERR_TP_NOT_TRUSTED)'; echo "$dev" ;;
        vencido) echo '  2) 4444444444444444444444444444444444444444 "Printou" (CSSMERR_TP_CERT_EXPIRED)'; echo "$dev" ;;
    esac
    echo "     identities found"
    echo
fi
echo "  Valid identities only"
case "$FAKE_IDS" in both | dev | parecido | vencido) echo "$dev" ;; esac
echo "     valid identities found"
SH
chmod +x "$fakebin/security"
choose() { # choose <both|dev|none> → stdout em $root/id.out, stderr em $root/id.err
    FAKE_IDS=$1 PATH="$fakebin:$PATH" scripts/build.sh --print-identity > "$root/id.out" 2> "$root/id.err"
}
warns() { grep -q "não vão persistir" "$root/id.err" && grep -q "scripts/make-signing-cert.sh" "$root/id.err"; }

printou_wins() {
    choose both || return 1
    [ "$(cat "$root/id.out")" = 2222222222222222222222222222222222222222 ] || return 1
    ! grep -q "não vão persistir" "$root/id.err"
}
check "identidade Printou vence o Apple Development" printou_wins

only_dev() {
    choose dev || return 1
    [ "$(cat "$root/id.out")" = "Apple Development: Teste (ABCDE12345)" ] || return 1
    warns
}
check "só Apple Development usa ele e avisa" only_dev

no_cert() {
    choose none || return 1
    [ "$(cat "$root/id.out")" = "-" ] || return 1
    warns
}
check "sem certificado assina ad-hoc e avisa" no_cert

not_printou() { # <parecido|vencido>: só o nome comum exatamente "Printou", e válido, conta
    choose "$1" || return 1
    [ "$(cat "$root/id.out")" = "Apple Development: Teste (ABCDE12345)" ] || return 1
    warns
}
check "certificado com nome parecido com Printou não é escolhido" not_printou parecido
check "certificado Printou vencido não é escolhido" not_printou vencido

# --- assinatura real com o certificado do keychain temporário --------------------------------------------
fake_app "$root/app1/Printou.app" /bin/ls 1
fake_app "$root/app2/Printou.app" /bin/cat 2
sign_with_build() { PRINTOU_SIGN_KEYCHAIN="$kc" scripts/build.sh --sign "$1"; }

app_has_requirement() {
    sign_with_build "$root/app1/Printou.app" || return 1
    requirement "$root/app1/Printou.app" |
        grep -qxF "designated => identifier \"app.printou.Printou\" and certificate leaf = H\"$sha1_lower\""
}
check "app assinado com Printou tem o requisito do certificado" app_has_requirement

same_requirement() {
    sign_with_build "$root/app2/Printou.app" || return 1
    local r1 r2
    r1=$(requirement "$root/app1/Printou.app")
    r2=$(requirement "$root/app2/Printou.app")
    [ -n "$r1" ] && [ "$r1" = "$r2" ] || return 1
    # Os binários (e o cdhash) são de fato diferentes.
    ! cmp -s "$root/app1/Printou.app/Contents/MacOS/Printou" "$root/app2/Printou.app/Contents/MacOS/Printou" || return 1
    [ "$(codesign -dvvv "$root/app1/Printou.app" 2>&1 | grep '^CDHash=')" != "$(codesign -dvvv "$root/app2/Printou.app" 2>&1 | grep '^CDHash=')" ]
}
check "binários diferentes com o mesmo certificado têm o mesmo requisito" same_requirement

# --- ci-signing.sh --------------------------------------------------------------------------------------
p12_b64=$(base64 -i "$out/printou-assinatura.p12" 2>/dev/null || true)
p12_pass=$(cat "$out/printou-assinatura-senha.txt" 2>/dev/null || true)
runner="$root/runner"
mkdir -p "$runner"
ci() { # ci <arquivo GITHUB_ENV> <args...>
    local env_file=$1
    shift
    RUNNER_TEMP="${CI_RUNNER:-$runner}" GITHUB_ENV="$env_file" scripts/ci-signing.sh "$@"
}
env_value() { sed -n "s/^$2=//p" "$1" | tail -n 1; }

ci_imports_and_signs() {
    PRINTOU_SIGN_P12="$p12_b64" PRINTOU_SIGN_P12_PASSWORD="$p12_pass" ci "$root/env-ok" import publicacao || return 1
    local identity keychain
    identity=$(env_value "$root/env-ok" PRINTOU_SIGN_IDENTITY)
    keychain=$(env_value "$root/env-ok" PRINTOU_SIGN_KEYCHAIN)
    [ "$identity" = "$sha1" ] || return 1
    [ -e "$keychain" ] || return 1
    case "$keychain" in "$runner"/*) ;; *) return 1 ;; esac
    fake_app "$root/app3/Printou.app" /bin/ls 3
    PRINTOU_SIGN_IDENTITY="$identity" PRINTOU_SIGN_KEYCHAIN="$keychain" scripts/build.sh --sign "$root/app3/Printou.app" || return 1
    codesign --verify --strict "$root/app3/Printou.app" || return 1
    requirement "$root/app3/Printou.app" |
        grep -qxF "designated => identifier \"app.printou.Printou\" and certificate leaf = H\"$sha1_lower\""
}
check "CI importa o p12 e assina com Printou" ci_imports_and_signs

# Passos do release.yml: o bloco de um passo vai do seu "- name:" até o próximo passo.
workflow=.github/workflows/release.yml
step_line() { grep -n -- "- name: $1\$" "$workflow" | head -n 1 | cut -d: -f1; }
step_block() {
    awk -v name="- name: $1" '
        index($0, name) && $0 ~ (name "$") {on=1; print; next}
        on && /^      - / {exit}
        on && /^  [a-z]/ {exit}
        on {print}' "$workflow"
}

workflow_imports_first() {
    local import_line dmg_line block check_block
    import_line=$(grep -n "ci-signing.sh import" "$workflow" | head -n 1 | cut -d: -f1)
    dmg_line=$(step_line "Gerar o DMG")
    [ -n "$import_line" ] && [ -n "$dmg_line" ] && [ "$import_line" -lt "$dmg_line" ] || return 1
    block=$(awk -v n="$import_line" 'NR<=n' "$workflow" | awk '/^      - /{b=""} {b=b $0 "\n"} END{printf "%s", b}')
    grep -q 'secrets.PRINTOU_SIGN_P12 }}' <<<"$block" || return 1
    grep -q 'secrets.PRINTOU_SIGN_P12_PASSWORD }}' <<<"$block" || return 1
    grep -q "steps.plan.outputs.publish == 'true'" <<<"$block" || return 1
    grep -q "github.event_name != 'pull_request'" <<<"$block" || return 1
    grep -q "publicacao" <<<"$block" || return 1
    # O make-dmg.sh não força mais a assinatura ad-hoc.
    ! grep -q 'PRINTOU_SIGN_IDENTITY="-"' scripts/make-dmg.sh || return 1
    grep -q '^\./scripts/build\.sh' scripts/make-dmg.sh || return 1
    check_block=$(step_block "Conferir o build da release")
    grep -q "get-task-allow" <<<"$check_block" || return 1
    grep -q "codesign --verify --strict" <<<"$check_block" || return 1
    grep -q "codesign -d -r-" <<<"$check_block" || return 1
    grep -q "certificate leaf" <<<"$check_block" || return 1
    grep -q "steps.plan.outputs.publish == 'true'" <<<"$check_block" || return 1
    grep -q 'if \[ "\$PUBLISH" = true \]' <<<"$check_block"
}
check "workflow importa antes do DMG e confere o requisito ao publicar" workflow_imports_first

# A linha ::error:: precisa dizer que falta o certificado de assinatura.
error_line() { grep '^::error::' "$1" | grep -qi "falta o certificado de assinatura"; }
publish_without_cert_fails() {
    local rc=0
    CI_RUNNER="$root/runner-sem" ci "$root/env-sem" import publicacao > "$root/sem.log" 2>&1 || rc=$?
    [ "$rc" != 0 ] || return 1
    error_line "$root/sem.log" || return 1
    ! grep -q PRINTOU_SIGN_IDENTITY "$root/env-sem" 2>/dev/null
}
check "publicação sem certificado falha" publish_without_cert_fails

publish_with_bad_p12_fails() {
    local rc=0 rc2=0
    PRINTOU_SIGN_P12=$(echo "isto não é um p12" | base64) PRINTOU_SIGN_P12_PASSWORD=x \
        CI_RUNNER="$root/runner-ruim1" ci "$root/env-ruim" import publicacao > "$root/ruim.log" 2>&1 || rc=$?
    [ "$rc" != 0 ] || return 1
    error_line "$root/ruim.log" || return 1
    ! grep -q PRINTOU_SIGN_IDENTITY "$root/env-ruim" 2>/dev/null || return 1
    # O p12 certo com a senha errada também não importa.
    PRINTOU_SIGN_P12="$p12_b64" PRINTOU_SIGN_P12_PASSWORD=senha-errada \
        RUNNER_TEMP="$root/runner-ruim" GITHUB_ENV="$root/env-ruim2" scripts/ci-signing.sh import publicacao \
        > "$root/ruim2.log" 2>&1 || rc2=$?
    [ "$rc2" != 0 ] || return 1
    error_line "$root/ruim2.log" || return 1
    [ ! -e "$root/runner-ruim/printou-signing" ]
}
check "publicação com p12 inválido falha" publish_with_bad_p12_fails

pr_without_cert_adhoc() {
    CI_RUNNER="$root/runner-pr" ci "$root/env-pr" import pr > "$root/pr.log" 2>&1 || return 1
    [ "$(env_value "$root/env-pr" PRINTOU_SIGN_IDENTITY)" = "-" ] || return 1
    grep -q '^::warning::' "$root/pr.log"
}
check "PR sem certificado assina ad-hoc e avisa" pr_without_cert_adhoc

cleanup_removes_keychain() {
    local keychain
    keychain=$(env_value "$root/env-ok" PRINTOU_SIGN_KEYCHAIN)
    [ -n "$keychain" ] && [ -e "$keychain" ] || return 1
    ci "$root/env-cleanup" cleanup || return 1
    [ ! -e "$keychain" ] || return 1
    [ ! -e "$runner/printou-signing" ] || return 1
    ! security list-keychains -d user | grep -qF "$keychain" || return 1
    [ "$(security list-keychains -d user)" = "$keychains_before" ]
}
check "cleanup apaga o keychain temporário" cleanup_removes_keychain

workflow_always_cleans() {
    local line dmg_line block
    line=$(grep -n "ci-signing.sh cleanup" "$workflow" | head -n 1 | cut -d: -f1)
    dmg_line=$(step_line "Gerar o DMG")
    [ -n "$line" ] && [ "$line" -gt "$dmg_line" ] || return 1
    block=$(awk -v n="$line" 'NR<=n' "$workflow" | awk '/^      - /{b=""} {b=b $0 "\n"} END{printf "%s", b}')
    grep -qE '^        if: always\(\)$' <<<"$block"
}
check "workflow limpa o keychain sempre" workflow_always_cleans

finish_keychains() {
    local kc_file
    for kc_file in "$kc" "$empty_kc"; do security delete-keychain "$kc_file" 2>/dev/null || true; done
    restore_keychains
    [ "$(security list-keychains -d user)" = "$keychains_before" ] && [ ! -e "$kc" ] && [ ! -e "$empty_kc" ]
}
check "testes de assinatura deixam a lista de keychains do usuário como estava" finish_keychains

[ "$failures" = 0 ]
