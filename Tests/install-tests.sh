#!/usr/bin/env bash
# Run the installer with stubbed downloads and macOS commands.
set -euo pipefail
cd "$(dirname "$0")/.."
here=$PWD
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
failures=0
check() { # check <label> <command...>
    local label=$1
    shift
    if "$@" >/dev/null 2>&1; then echo "✅ release: $label"; else echo "❌ release: $label"; failures=$((failures + 1)); fi
}
stubs="$root/bin"
mkdir -p "$stubs"
cat > "$stubs/curl" <<'STUB'
#!/bin/bash
printf 'curl %s\n' "$*" >> "$CALL_LOG"
out=
url=
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o|--output) out=$2; shift ;;
        http*) url=$1 ;;
    esac
    shift
done
case "$url" in
    */releases/latest) printf 'https://github.com/LucasRuon/printou/releases/tag/v%s' "$TEST_VERSION" ;;
    *.sha256) shasum -a 256 "$FAKE_DMG" > "$out" ;;
    *.dmg) /bin/cp "$FAKE_DMG" "$out" ;;
    *) exit 1 ;;
esac
STUB
cat > "$stubs/hdiutil" <<'STUB'
#!/bin/bash
printf 'hdiutil %s\n' "$*" >> "$CALL_LOG"
[ "$1" = attach ] || exit 0
while [ "$#" -gt 0 ]; do
    if [ "$1" = -mountpoint ]; then
        mkdir -p "$2"
        /bin/cp -R "$SOURCE_APP" "$2/Printou.app"
        exit
    fi
    shift
done
exit 1
STUB
cat > "$stubs/codesign" <<'STUB'
#!/bin/bash
[ "$1" = --verify ] && exit 0
[ "$1" = -d ] && [ "$2" = -r- ] || exit 1
target=${@: -1}
case "$target" in */.printou.*) echo "$target: Permission denied" >&2; exit 1 ;; esac
requirement=$(cat "$target/Contents/requirement.txt")
case "$requirement" in cdhash*) printf '# designated => %s\n' "$requirement" ;; *) printf 'designated => %s\n' "$requirement" ;; esac
STUB
cat > "$stubs/tccutil" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >> "$TCC_LOG"
printf 'tccutil %s\n' "$*" >> "$CALL_LOG"
exit "${TCC_FAIL:-0}"
STUB
cat > "$stubs/open" <<'STUB'
#!/bin/bash
printf 'open %s\n' "$*" >> "$CALL_LOG"
STUB
for name in osascript pgrep; do
    printf '#!/bin/bash\nexit 1\n' > "$stubs/$name"
done
cat > "$stubs/uname" <<'STUB'
#!/bin/bash
case "$1" in -s) echo Darwin ;; -m) echo arm64 ;; *) exit 1 ;; esac
STUB
printf '#!/bin/bash\necho 26.0\n' > "$stubs/sw_vers"
chmod +x "$stubs/"*
unset PRINTOU_VERSION
export PATH="$stubs:$PATH"
export FAKE_DMG="$root/fake.dmg"
printf 'fake disk image\n' > "$FAKE_DMG"
notice='▸ Printou’s signature changed. macOS will ask for permissions again one last time.'
cert='identifier "app.printou.Printou" and certificate leaf = H"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"'
bundle() {
    local app=$1 version=$2 requirement=$3
    mkdir -p "$app/Contents/MacOS"
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.printou.Printou</string>
<key>CFBundleShortVersionString</key><string>$version</string>
</dict></plist>
PLIST
    printf '#!/bin/bash\n# executable for version %s\nexit 0\n' "$version" > "$app/Contents/MacOS/Printou"
    chmod +x "$app/Contents/MacOS/Printou"
    printf '%s\n' "$requirement" > "$app/Contents/requirement.txt"
}
case_number=0
run_case() {
    local old_version=$1 old_requirement=$2 new_version=$3 fail=$4 new_requirement=${5:-$cert}
    case_number=$((case_number + 1))
    case_root="$root/case-$case_number"
    export PRINTOU_DEST="$case_root/dest" SOURCE_APP="$case_root/source/Printou.app"
    export CALL_LOG="$case_root/calls" TCC_LOG="$case_root/tcc" TEST_VERSION=$new_version TCC_FAIL=$fail
    mkdir -p "$PRINTOU_DEST"
    : > "$CALL_LOG"
    : > "$TCC_LOG"
    app="$PRINTOU_DEST/Printou.app"
    [ -z "$old_version" ] || bundle "$app" "$old_version" "$old_requirement"
    bundle "$SOURCE_APP" "$new_version" "$new_requirement"
    status=0
    bash "$here/scripts/install.sh" > "$case_root/output" 2>&1 || status=$?
}
installed() {
    [ "$status" = 0 ] &&
    [ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$TEST_VERSION" ] &&
    cmp -s "$SOURCE_APP/Contents/MacOS/Printou" "$app/Contents/MacOS/Printou"
}
reset_before_open() {
    installed &&
    [ "$(cat "$TCC_LOG")" = 'reset All app.printou.Printou' ] &&
    [ "$(wc -l < "$TCC_LOG" | tr -d ' ')" = 1 ] &&
    grep -qxF "$notice" "$case_root/output" &&
    awk '/^tccutil / {reset=NR} /^open / {opened=NR} END {exit !(reset && opened && reset < opened)}' "$CALL_LOG"
}
kept() {
    installed && [ ! -s "$TCC_LOG" ] && ! grep -qF "$notice" "$case_root/output"
}
failed_reset() {
    reset_before_open && grep -qF 'System Settings › Privacy & Security' "$case_root/output"
}
up_to_date() {
    [ "$status" = 0 ] && [ ! -s "$TCC_LOG" ] &&
    ! grep -E '^curl .*\.dmg([[:space:]]|$)' "$CALL_LOG" &&
    ! grep -qF "$notice" "$case_root/output"
}
isolated() {
    [ "$(command -v tccutil)" = "$stubs/tccutil" ] &&
    [ "$(command -v curl)" = "$stubs/curl" ] &&
    [ "$(command -v hdiutil)" = "$stubs/hdiutil" ]
}
run_case 1.2.3 'cdhash H"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"' 1.2.4 0
check "installer resets permissions when a certificate replaces a cdhash" reset_before_open
run_case 1.2.3 'identifier "app.printou.Printou" and certificate leaf = H"cccccccccccccccccccccccccccccccccccccccc"' 1.2.4 0
check "installer resets permissions when the certificate changes" reset_before_open
run_case 1.2.4 "$cert" 1.2.5 0
check "installer keeps permissions for the same certificate" kept
run_case '' '' 1.2.4 0
check "first install leaves permissions untouched" kept
run_case 1.2.3 'cdhash H"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"' 1.2.4 1
check "installation succeeds even if tccutil fails" failed_reset
run_case 1.2.4 "$cert" 1.2.4 0
check "up-to-date version leaves permissions untouched" up_to_date
run_case 1.2.5 "$cert" 1.2.4 0
check "a newer installed version leaves permissions untouched" up_to_date
run_case 1.2.4 "$cert" 1.2.5 0
check "installer reads the new requirement without access to root staging" kept
PRINTOU_VERSION=1.2.3 run_case 1.2.3 'cdhash H"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"' 1.2.3 0 'cdhash H"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"'
check "reinstalling the same ad hoc build leaves permissions untouched" kept
check "installer tests stub tccutil and avoid network access" isolated
[ "$failures" = 0 ]
