#!/usr/bin/env bash
# Test release planning, notes, VM exceptions and installation instructions offline.
# Usage: bash Tests/release-tests.sh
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
fails() { ! "$@"; }

repo="$root/repo"
mkdir -p "$repo/scripts" "$repo/Resources" "$repo/Sources" "$repo/docs"
cp scripts/release-plan.sh "$repo/scripts/"
git -C "$repo" init -q -b main
git -C "$repo" config user.name test
git -C "$repo" config user.email test@example.invalid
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
commit "first"
check "new version publishes" grep -qx "publish=true" <(plan HEAD)
check "plan reports the tag" grep -qx "tag=v1.0.0" <(plan HEAD)

git -C "$repo" tag v1.0.0
check "existing release skips publication" grep -qx "publish=false" <(plan HEAD)

echo site > "$repo/docs/index.md"
commit "docs only"
check "docs-only changes pass" grep -qx "publish=false" <(plan HEAD)

git -C "$repo" switch -qc feature
echo changed > "$repo/Sources/main.swift"
commit "app change"
check "app changes require a version bump" fails plan HEAD main
check "no-release label bypasses the version check" env RELEASE_PLAN_NO_RELEASE=1 "$repo/scripts/release-plan.sh" HEAD main
check "PR failure explains what to bump" grep -qF "Bump CFBundleShortVersionString" <(plan HEAD main 2>&1 || true)
check "push without a version bump skips publication" grep -qx "publish=false" <(plan HEAD)
check "push without a version bump warns" grep -qF "::warning::App files changed after v1.0.0" <(plan HEAD)
set_version 1.1.0
commit "bump version"
check "PR with a version bump passes" grep -qx "publish=false" <(plan HEAD main)
check "push with a version bump publishes" grep -qx "publish=true" <(plan HEAD)

set_version abc
commit "invalid version"
check "invalid version fails" fails plan HEAD

GITHUB_OUTPUT="$root/output" plan HEAD~1 >/dev/null
check "outputs go to GITHUB_OUTPUT" grep -qx "version=1.1.0" "$root/output"

python3 -I -B - "$here/scripts/release-notes.py" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("notes", sys.argv[1])
notes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notes)
body = "## Goal\nx\n\n## Release notes\n- Faster capture\n- Fix zoom (#7)\n\n## Verification\n- tests\n"
pulls = [{"number": 7, "title": "Capture", "body": body},
         {"number": 8, "title": "Docs only", "body": "## Goal\nREADME"}]
result = notes.compose("o/r", "v1.2.0", "abc", "v1.1.0", pulls)
assert "- Faster capture (#7)" in result.splitlines()
assert "- Fix zoom (#7)" in result.splitlines()
assert "tests" not in result and "Docs only" not in result
assert "releases/download/v1.2.0/install.sh" in result
assert notes.PR_SUBJECT.search("Merge pull request #12 from o/b").group(1) == "12"
assert notes.PR_SUBJECT.search("Fix (#13)").group(2) == "13"
assert notes.release_section("## Notas da release\n- Legacy") == ["- Legacy"]
assert "- Docs only (#8)" in notes.compose("o/r", "v1.2.0", "abc", None, pulls[1:])
assert "## Install or update" in result.splitlines()
assert "closes and replaces the existing copy" in result
assert "Screen Recording permission again" in result
assert "Updates signed with the same certificate preserve permissions." in result
assert "SHA-256 of `Printou-1.2.0.dmg`: `abc`" in result.splitlines()
assert "- Maintenance release." in notes.compose("o/r", "v1.2.0", "abc", None, []).splitlines()
print("✅ release: English release notes")
PY

# Exercise the same status and log checks the release workflow uses.
result_filter() {
    printf '%s\n' "${@:2}" > "$root/log"
    bash scripts/check-selftest.sh "$root/log" "$1"
}
test_filter() {
    local ocr='FAIL  Portuguese OCR — Vision (CRImageReaderError error 9.)'
    local failure='RESULT: 1 failure(s)'
    local pass='RESULT: all passed'
    grep -qF 'bash scripts/check-selftest.sh "$log" "$status"' .github/workflows/release.yml &&
    result_filter 0 "$pass" &&
    result_filter 1 "$ocr" "$failure" &&
    fails result_filter 1 "$ocr" "FAIL  Other" 'RESULT: 2 failure(s)' &&
    fails result_filter 1 "${ocr/9/90}" "$failure" &&
    fails result_filter 1 "${ocr/Portuguese OCR/Other}" "$failure" &&
    fails result_filter 1 "$failure" &&
    fails result_filter 1 "$ocr" &&
    fails result_filter 1 "$pass" &&
    fails result_filter 0 "FAIL  Other" "$pass" &&
    fails result_filter 0 "$pass" "incomplete"
}
check "selftest result filter" test_filter

python3 -I - "scripts/dmg/Read Me - Leia-me.txt" <<'PY'
from pathlib import Path
import sys

guide = Path(sys.argv[1])
text = guide.read_text(encoding="utf-8")
for number, line in enumerate(text.splitlines(), 1):
    if len(line) > 80:
        sys.exit(f"{guide}:{number}: {len(line)} characters (limit 80): {line}")
print("✅ release: readme line limit")

en, pt = text.split("\n" + "-" * 72 + "\n")
command = "xattr -dr com.apple.quarantine /Applications/Printou.app"
url = "https://lucasruon.github.io/printou/"
for section, phrases in [
    (en, ["not notarized by Apple", "paid Apple Developer account",
          "System Settings › Privacy & Security › Open Anyway", command,
          "Screen Recording", url]),
    (pt, ["n\u00e3o \u00e9 notarizado pela Apple", "conta de desenvolvedor paga",
          "Ajustes do Sistema › Privacidade e Seguran\u00e7a › Abrir Mesmo Assim", command,
          "Grava\u00e7\u00e3o de Tela", url]),
]:
    offset = 0
    for phrase in phrases:
        offset = section.index(phrase, offset) + len(phrase)
print("✅ release: bilingual first launch guide")
PY

# Run the signing, installation and documentation checks from the same entry point.
for suite in signing install docs; do
    bash "$here/Tests/$suite-tests.sh" || failures=$((failures + 1))
done

[ "$failures" -eq 0 ]
