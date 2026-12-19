#!/usr/bin/env bash
# Test Printou certificate generation, identity selection, CI signing,
# and release.yml integration without network access or a Swift build.
# Certificates live only in temporary keychains. Clean them up and restore
# the user’s keychain search list on exit. Never open the login keychain.
# Usage: bash Tests/signing-tests.sh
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

check() { # check <label> <command...>
    local label=$1
    shift
    if "$@" >/dev/null 2>&1; then echo "✅ release: $label"; else echo "❌ release: $label"; failures=$((failures + 1)); fi
}

# Keep identities from the calling environment out of these tests.
unset PRINTOU_SIGN_IDENTITY PRINTOU_SIGN_KEYCHAIN PRINTOU_KEYCHAIN PRINTOU_SIGN_P12 PRINTOU_SIGN_P12_PASSWORD GITHUB_ENV

new_keychain() { # new_keychain <file>
    security create-keychain -p test "$1"
    restore_keychains # create-keychain can modify the user’s search list
    security set-keychain-settings "$1"
    security unlock-keychain -p test "$1"
}
printou_sha1s() { # SHA-1 hashes of Printou certificates in this keychain
    security find-certificate -a -c Printou -Z "$1" 2>/dev/null | awk '/^SHA-1 hash:/{print $3}'
}
lower() { tr 'A-F' 'a-f'; }
requirement() { codesign -d -r- "$1" 2>/dev/null; }
fake_app() { # fake_app <.app folder> <source executable> <CFBundleVersion>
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
out="$root/signing"
set +e
PRINTOU_KEYCHAIN="$kc" scripts/make-signing-cert.sh "$out" > "$root/cert1.log" 2>&1
cert_rc=$?
set -e
sha1=$(printou_sha1s "$kc" | head -n 1)
sha1_lower=$(printf '%s' "$sha1" | lower)

# The login keychain is the default. Stub security so the real keychain stays closed.
fakebin_login="$root/fakebin-login"
mkdir -p "$fakebin_login"
security find-certificate -a -c Printou -p "$kc" > "$root/printou.pem" 2>/dev/null || true
cat > "$fakebin_login/security" <<SH
#!/bin/bash
echo "\$*" >> "$root/security-login.log"
case "\$1" in
    login-keychain) echo '    "$root/mock-login.keychain-db"' ;;
    find-certificate) case "\$*" in *"$root/mock-login.keychain-db"*) cat "$root/printou.pem" ;; esac ;;
    *) exit 1 ;;
esac
SH
chmod +x "$fakebin_login/security"
set +e
PATH="$fakebin_login:$PATH" scripts/make-signing-cert.sh "$root/signing-login" > /dev/null 2>&1
login_rc=$?
empty_kc="$root/empty.keychain-db"
new_keychain "$empty_kc"
PRINTOU_KEYCHAIN="$empty_kc" scripts/make-signing-cert.sh "$here/build/signing-in-repo" > /dev/null 2>&1
inrepo_rc=$?
run_id=$(basename "$root") # unique per run: cleanup only removes folders these tests created
case_dir="$(printf '%s' "$here" | tr '[:upper:]' '[:lower:]')/build/signing-case-$run_id"
PRINTOU_KEYCHAIN="$empty_kc" scripts/make-signing-cert.sh "$case_dir" > /dev/null 2>&1
case_rc=$?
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
    # Check that codesign includes the certificate in the executable’s designated requirement.
    cp /bin/echo "$root/exe"
    codesign --force --keychain "$kc" --sign "$sha1" "$root/exe" || return 1
    requirement "$root/exe" | grep -qF "certificate leaf = H\"$sha1_lower\"" || return 1
    # Reject a destination inside the repository before creating files.
    [ "$inrepo_rc" != 0 ] || return 1
    [ ! -e "$here/build/signing-in-repo" ] || return 1
    [ -z "$(printou_sha1s "$empty_kc")" ] || return 1
    # The default is the login keychain.
    [ "$login_rc" = 1 ] || return 1
    grep -q "find-certificate.*$root/mock-login.keychain-db" "$root/security-login.log" || return 1
    [ ! -e "$root/signing-login" ]
}
check "new certificate signs an executable and exports a p12" cert_created_signs

other_case_refused() {
    [ "$case_rc" != 0 ] && [ ! -e "$here/build/signing-case-$run_id" ] && [ -z "$(printou_sha1s "$empty_kc")" ]
}
check "reject the repository path in different capitalization" other_case_refused
rm -rf "$here/build/signing-case-$run_id"

existing_not_recreated() {
    local rc=0
    PRINTOU_KEYCHAIN="$kc" scripts/make-signing-cert.sh "$root/signing2" || rc=$?
    [ "$rc" = 1 ] || return 1
    [ "$(printou_sha1s "$kc" | wc -l | tr -d ' ')" = 1 ] || return 1
    [ "$(printou_sha1s "$kc")" = "$sha1" ] || return 1
    [ ! -e "$root/signing2" ]
}
check "existing certificate is preserved" existing_not_recreated

# Refusals: exit code 2, nothing imported into the keychain, nothing written or overwritten.
make_cert() { # make_cert <folder> → exit code; output in $root/make.log
    local rc=0
    PRINTOU_KEYCHAIN="$empty_kc" scripts/make-signing-cert.sh "$1" > "$root/make.log" 2>&1 || rc=$?
    echo "$rc"
}
refused() { [ "$1" = 2 ] && [ -z "$(printou_sha1s "$empty_kc")" ]; }

saved_password_kept() {
    local dir="$root/pass-exists"
    mkdir -p "$dir" && echo old > "$dir/printou-assinatura-senha.txt"
    refused "$(make_cert "$dir")" || return 1
    [ "$(cat "$dir/printou-assinatura-senha.txt")" = old ] && [ ! -e "$dir/printou-assinatura.p12" ]
}
check "never overwrite an existing password file" saved_password_kept

saved_p12_kept() {
    local dir="$root/p12-exists"
    mkdir -p "$dir" && echo old > "$dir/printou-assinatura.p12"
    refused "$(make_cert "$dir")" || return 1
    [ "$(cat "$dir/printou-assinatura.p12")" = old ] && [ ! -e "$dir/printou-assinatura-senha.txt" ]
}
check "never overwrite an existing p12" saved_p12_kept

dangling_symlink_refused() { # dangling_symlink_refused <file name>
    local dir="$root/link-$1"
    mkdir -p "$dir" && ln -s "$root/link-target-$1" "$dir/$1"
    refused "$(make_cert "$dir")" || return 1
    [ ! -e "$root/link-target-$1" ] && [ -L "$dir/$1" ]
}
check "reject a dangling symlink at the p12 destination" dangling_symlink_refused printou-assinatura.p12
check "reject a dangling symlink at the password destination" dangling_symlink_refused printou-assinatura-senha.txt

# ".." through a folder that does not exist yet hides the repository from the first check.
made_build=0
[ -d "$here/build" ] || { mkdir "$here/build" && made_build=1; }
root_phys=$(cd "$root" && pwd -P)
ups=""
depth=$(printf '%s' "$root_phys" | tr -cd / | wc -c | tr -d ' ')
for _ in $(seq 0 "$depth"); do ups="$ups/.."; done # climb out of nx-dotdot and up to /
dotdot_refused() {
    local target="$here/build/signing-dotdot-$run_id"
    [ ! -e "$target" ] || return 1
    refused "$(make_cert "$root/nx-dotdot$ups$target")" || return 1
    [ "$(cd "$target" 2>/dev/null && pwd -P)" = "$(cd "$here" && pwd -P)/build/signing-dotdot-$run_id" ] || return 1 # the path really led here
    [ -z "$(ls -A "$target")" ]
}
check "reject a path that reaches the repository through .." dotdot_refused
rm -rf "$here/build/signing-dotdot-$run_id"

symlink_into_repo_refused() {
    local target="$here/build/signing-link-$run_id"
    [ ! -e "$target" ] || return 1
    ln -s "$here/build" "$root/repo-link"
    refused "$(make_cert "$root/nx-link/../repo-link/signing-link-$run_id")" || return 1
    [ -d "$target" ] || return 1 # the path really led here
    [ -z "$(ls -A "$target")" ]
}
check "reject a path that reaches the repository through a symlink" symlink_into_repo_refused
rm -rf "$here/build/signing-link-$run_id"
if [ "$made_build" = 1 ]; then rmdir "$here/build" 2>/dev/null || true; fi

import_failure_keeps_key() {
    local dir="$root_phys/import-fails" rc=0 # the message names the physical path
    PRINTOU_KEYCHAIN="$root/missing.keychain-db" scripts/make-signing-cert.sh "$dir" > "$root/import.log" 2>&1 || rc=$?
    [ "$rc" = 2 ] || return 1
    grep -qF "The key is saved in $dir/printou-assinatura.p12" "$root/import.log" || return 1
    [ "$(stat -f %Lp "$dir/printou-assinatura.p12")" = 600 ] || return 1
    [ "$(stat -f %Lp "$dir/printou-assinatura-senha.txt")" = 600 ] || return 1
    /usr/bin/openssl pkcs12 -in "$dir/printou-assinatura.p12" -noout -passin "file:$dir/printou-assinatura-senha.txt"
}
check "save the key before importing it and say where it is when the import fails" import_failure_keeps_key

# A full disk while saving: the password copy fails after the .p12 was written.
fakebin_cp="$root/fakebin-cp"
mkdir -p "$fakebin_cp"
cat > "$fakebin_cp/cp" <<'SH'
#!/bin/bash
case "${@: -1}" in *-senha.txt) echo partial > "${@: -1}"; echo "cp: No space left on device" >&2; exit 1 ;; esac
exec /bin/cp "$@"
SH
chmod +x "$fakebin_cp/cp"
failed_copy_cleans_up() {
    local dir="$root_phys/copy-fails" rc=0
    PATH="$fakebin_cp:$PATH" PRINTOU_KEYCHAIN="$empty_kc" scripts/make-signing-cert.sh "$dir" > "$root/copy.log" 2>&1 || rc=$?
    refused "$rc" || return 1
    grep -q "Removed the partial files" "$root/copy.log" || return 1
    [ ! -e "$dir/printou-assinatura.p12" ] && [ ! -e "$dir/printou-assinatura-senha.txt" ] || return 1
    # The folder is usable again right away. This imports a certificate: keep this the last use of $empty_kc.
    [ "$(make_cert "$dir")" = 0 ] && [ -s "$dir/printou-assinatura.p12" ]
}
check "remove partial files when saving the key fails, so the folder can be reused" failed_copy_cleans_up

# --- build.sh identity selection (stubbed security) ---------------------------------------------
fakebin="$root/fakebin"
mkdir -p "$fakebin"
cat > "$fakebin/security" <<'SH'
#!/bin/bash
[ "$1" = find-identity ] || exit 1
valid=0
for a in "$@"; do [ "$a" = -v ] && valid=1; done
dev='  1) 1111111111111111111111111111111111111111 "Apple Development: Test (ABCDE12345)"'
printou='  2) 2222222222222222222222222222222222222222 "Printou" (CSSMERR_TP_NOT_TRUSTED)'
echo "Policy: Code Signing"
if [ "$valid" = 0 ]; then
    echo "  Matching identities"
    case "$FAKE_IDS" in
        both) echo "$dev"; echo "$printou" ;;
        dev) echo "$dev" ;;
        similar) echo '  2) 3333333333333333333333333333333333333333 "Printou Test" (CSSMERR_TP_NOT_TRUSTED)'; echo "$dev" ;;
        expired) echo '  2) 4444444444444444444444444444444444444444 "Printou" (CSSMERR_TP_CERT_EXPIRED)'; echo "$dev" ;;
    esac
    echo "     identities found"
    echo
fi
echo "  Valid identities only"
case "$FAKE_IDS" in both | dev | similar | expired) echo "$dev" ;; esac
echo "     valid identities found"
SH
chmod +x "$fakebin/security"
choose() { # choose <both|dev|none> → stdout in $root/id.out, stderr in $root/id.err
    FAKE_IDS=$1 PATH="$fakebin:$PATH" scripts/build.sh --print-identity > "$root/id.out" 2> "$root/id.err"
}
warns() { grep -q "will not persist" "$root/id.err" && grep -q "scripts/make-signing-cert.sh" "$root/id.err"; }

printou_wins() {
    choose both || return 1
    [ "$(cat "$root/id.out")" = 2222222222222222222222222222222222222222 ] || return 1
    ! grep -q "will not persist" "$root/id.err"
}
check "Printou identity takes precedence over Apple Development" printou_wins

only_dev() {
    choose dev || return 1
    [ "$(cat "$root/id.out")" = "Apple Development: Test (ABCDE12345)" ] || return 1
    warns
}
check "fallback to Apple Development produces a warning" only_dev

no_cert() {
    choose none || return 1
    [ "$(cat "$root/id.out")" = "-" ] || return 1
    warns
}
check "fallback to ad hoc signing produces a warning" no_cert

not_printou() {
    choose "$1" || return 1
    [ "$(cat "$root/id.out")" = "Apple Development: Test (ABCDE12345)" ] || return 1
    warns
}
check "reject similar certificate names" not_printou similar
check "reject expired Printou certificate" not_printou expired

# --- sign with a real certificate from the temporary keychain --------------------------------------------
fake_app "$root/app1/Printou.app" /bin/ls 1
fake_app "$root/app2/Printou.app" /bin/cat 2
sign_with_build() { PRINTOU_SIGN_KEYCHAIN="$kc" scripts/build.sh --sign "$1"; }

app_has_requirement() {
    sign_with_build "$root/app1/Printou.app" || return 1
    requirement "$root/app1/Printou.app" |
        grep -qxF "designated => identifier \"app.printou.Printou\" and certificate leaf = H\"$sha1_lower\""
}
check "Printou-signed app has the certificate requirement" app_has_requirement

same_requirement() {
    sign_with_build "$root/app2/Printou.app" || return 1
    local r1 r2
    r1=$(requirement "$root/app1/Printou.app")
    r2=$(requirement "$root/app2/Printou.app")
    [ -n "$r1" ] && [ "$r1" = "$r2" ] || return 1
    # Verify that the binaries and their cdhash values differ.
    ! cmp -s "$root/app1/Printou.app/Contents/MacOS/Printou" "$root/app2/Printou.app/Contents/MacOS/Printou" || return 1
    [ "$(codesign -dvvv "$root/app1/Printou.app" 2>&1 | grep '^CDHash=')" != "$(codesign -dvvv "$root/app2/Printou.app" 2>&1 | grep '^CDHash=')" ]
}
check "different binaries signed with the same certificate share a requirement" same_requirement

# --- ci-signing.sh --------------------------------------------------------------------------------------
p12_b64=$(base64 -i "$out/printou-assinatura.p12" 2>/dev/null || true)
p12_pass=$(cat "$out/printou-assinatura-senha.txt" 2>/dev/null || true)
runner="$root/runner"
mkdir -p "$runner"
ci() { # ci <GITHUB_ENV file> <args...>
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
check "CI imports the p12 and signs with Printou" ci_imports_and_signs

# A release.yml step starts at "- name:" and ends before the next step.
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
    dmg_line=$(step_line "Build DMG")
    [ -n "$import_line" ] && [ -n "$dmg_line" ] && [ "$import_line" -lt "$dmg_line" ] || return 1
    block=$(awk -v n="$import_line" 'NR<=n' "$workflow" | awk '/^      - /{b=""} {b=b $0 "\n"} END{printf "%s", b}')
    grep -q 'secrets.PRINTOU_SIGN_P12 }}' <<<"$block" || return 1
    grep -q 'secrets.PRINTOU_SIGN_P12_PASSWORD }}' <<<"$block" || return 1
    grep -q "steps.plan.outputs.publish == 'true'" <<<"$block" || return 1
    grep -q "github.event_name != 'pull_request'" <<<"$block" || return 1
    grep -q "publicacao" <<<"$block" || return 1
    # make-dmg.sh must respect the selected signing identity.
    ! grep -q 'PRINTOU_SIGN_IDENTITY="-"' scripts/make-dmg.sh || return 1
    grep -q '^\./scripts/build\.sh' scripts/make-dmg.sh || return 1
    check_block=$(step_block "Verify release build")
    grep -q "get-task-allow" <<<"$check_block" || return 1
    grep -q "codesign --verify --strict" <<<"$check_block" || return 1
    grep -q "codesign -d -r-" <<<"$check_block" || return 1
    grep -q "certificate leaf" <<<"$check_block" || return 1
    grep -q "steps.plan.outputs.publish == 'true'" <<<"$check_block" || return 1
    grep -q 'if \[ "\$PUBLISH" = true \]' <<<"$check_block"
}
check "workflow imports before building the DMG and verifies the requirement on publish" workflow_imports_first

# The ::error:: line must identify the missing signing certificate.
error_line() { grep '^::error::' "$1" | grep -qi "Missing signing certificate"; }
publish_without_cert_fails() {
    local rc=0
    CI_RUNNER="$root/runner-missing" ci "$root/env-missing" import publicacao > "$root/missing.log" 2>&1 || rc=$?
    [ "$rc" != 0 ] || return 1
    error_line "$root/missing.log" || return 1
    ! grep -q PRINTOU_SIGN_IDENTITY "$root/env-missing" 2>/dev/null
}
check "publishing fails without a certificate" publish_without_cert_fails

publish_with_bad_p12_fails() {
    local rc=0 rc2=0
    PRINTOU_SIGN_P12=$(echo "not a p12" | base64) PRINTOU_SIGN_P12_PASSWORD=x \
        CI_RUNNER="$root/runner-invalid1" ci "$root/env-invalid" import publicacao > "$root/invalid.log" 2>&1 || rc=$?
    [ "$rc" != 0 ] || return 1
    error_line "$root/invalid.log" || return 1
    ! grep -q PRINTOU_SIGN_IDENTITY "$root/env-invalid" 2>/dev/null || return 1
    # A valid p12 with the wrong password must also fail to import.
    PRINTOU_SIGN_P12="$p12_b64" PRINTOU_SIGN_P12_PASSWORD=wrong-password \
        RUNNER_TEMP="$root/runner-invalid" GITHUB_ENV="$root/env-invalid2" scripts/ci-signing.sh import publicacao \
        > "$root/invalid2.log" 2>&1 || rc2=$?
    [ "$rc2" != 0 ] || return 1
    error_line "$root/invalid2.log" || return 1
    [ ! -e "$root/runner-invalid/printou-signing" ]
}
check "publishing fails with an invalid p12" publish_with_bad_p12_fails

pr_without_cert_adhoc() {
    CI_RUNNER="$root/runner-pr" ci "$root/env-pr" import pr > "$root/pr.log" 2>&1 || return 1
    [ "$(env_value "$root/env-pr" PRINTOU_SIGN_IDENTITY)" = "-" ] || return 1
    grep -q '^::warning::' "$root/pr.log"
}
check "PR fallback to ad hoc signing produces a warning" pr_without_cert_adhoc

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
check "cleanup removes the temporary keychain" cleanup_removes_keychain

workflow_always_cleans() {
    local line dmg_line block
    line=$(grep -n "ci-signing.sh cleanup" "$workflow" | head -n 1 | cut -d: -f1)
    dmg_line=$(step_line "Build DMG")
    [ -n "$line" ] && [ "$line" -gt "$dmg_line" ] || return 1
    block=$(awk -v n="$line" 'NR<=n' "$workflow" | awk '/^      - /{b=""} {b=b $0 "\n"} END{printf "%s", b}')
    grep -qE '^        if: always\(\)$' <<<"$block"
}
check "workflow always cleans up the keychain" workflow_always_cleans

finish_keychains() {
    local kc_file
    for kc_file in "$kc" "$empty_kc"; do security delete-keychain "$kc_file" 2>/dev/null || true; done
    restore_keychains
    [ "$(security list-keychains -d user)" = "$keychains_before" ] && [ ! -e "$kc" ] && [ ! -e "$empty_kc" ]
}
check "signing tests restore the user’s keychain search list" finish_keychains

[ "$failures" = 0 ]
