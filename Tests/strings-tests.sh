#!/usr/bin/env bash
# Exercise the checker on a clean copy and on one defect at a time.
set -euo pipefail
cd "$(dirname "$0")/.."
bash Tests/strings-check.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp -R Sources scripts Tests Resources .github "$tmp/"
cd "$tmp"

reject() {
    local code=0
    bash Tests/strings-check.sh >out 2>&1 || code=$?
    if [[ $code != 1 ]] || ! grep -Fq "$1" out; then cat out; exit 1; fi
}
for statement in 'String(localized: "Untranslated")' 'Text("Untranslated")' 'HUD.error("Untranslated")' 'Toggle("Untranslated", isOn: $state)'; do
    echo "$statement" >Sources/Example.swift
    reject Untranslated
done
rm Sources/Example.swift
echo 'PASS missing translation'
catalog=Resources/pt-BR.lproj/Localizable.strings
cp "$catalog" backup
echo '"Dead key" = "Dead key";' >> "$catalog"
echo '// Text("Dead key")' >Sources/Example.swift
reject 'Dead key'
mv backup "$catalog"
echo 'PASS unused translation'
for directory in Sources scripts Tests .github; do
    printf '\n// \303\243\n' >"$directory/Example.swift"
    reject "$directory/Example.swift:2"
    rm "$directory/Example.swift"
done
echo 'PASS accent guard'
python3 - <<'PY'
from pathlib import Path
import json, plistlib, re, subprocess

def strings(path):
    return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", path]))

workflow = Path(".github/workflows/release.yml").read_text()
assert "pull_request:" in workflow and "opened, synchronize" in workflow
assert re.search(r"^      - name: .*\n        run: bash Tests/strings-check.sh$", workflow, re.M)
print("PASS workflow")
info = plistlib.loads(Path("Resources/Info.plist").read_bytes())
assert info["CFBundleDevelopmentRegion"] == "en"
names = {item["CFBundleTypeName"] for item in info["CFBundleDocumentTypes"]}
assert names == {"Image", "Printou Project", "Video"}
assert "cp -R Resources/*.lproj" in Path("scripts/build.sh").read_text()
en, pt = (strings(f"Resources/{lang}.lproj/InfoPlist.strings") for lang in ("en", "pt-BR"))
for key, value in {"Image":"Imagem", "Printou Project":"Projeto do Printou", "Video":"V\u00eddeo"}.items():
    assert en[key] == key and pt[key] == value
for key, word, translation in [("NSCameraUsageDescription", "camera", "c\u00e2mera"),
                              ("NSMicrophoneUsageDescription", "microphone", "microfone")]:
    assert info[key] == en[key] and word in en[key] and translation in pt[key]
print("PASS bundle metadata")
catalog = strings("Resources/pt-BR.lproj/Localizable.strings")
key = "Use {date}, {time}, and {app}. Example: %@"
assert key in Path("Sources/Printou/Settings/SettingsWindow.swift").read_text()
assert re.findall(r"{\w+}", catalog[key]) == ["{date}", "{time}", "{app}"]
print("PASS filename help")
PY

# Verify macOS lookup in the actual app resource layout without launching Printou.
app=LanguageProbe.app/Contents
mkdir -p "$app/MacOS" "$app/Resources"
cp Resources/Info.plist "$app/"
cp -R Resources/*.lproj "$app/Resources/"
plutil -replace CFBundleIdentifier -string app.printou.LanguageProbe "$app/Info.plist"
cat > probe.swift <<'SWIFT'
import Foundation
let bundle = Bundle.main
let expected = CommandLine.arguments[1]
let table = bundle.url(forResource: "InfoPlist", withExtension: "strings",
                       subdirectory: nil, localization: expected)!
let fields = try PropertyListSerialization.propertyList(from: Data(contentsOf: table), format: nil) as! [String:String]
precondition(bundle.preferredLocalizations.first == expected)
for key in ["NSCameraUsageDescription", "NSMicrophoneUsageDescription"] {
    precondition(bundle.object(forInfoDictionaryKey: key) as? String == fields[key]!)
}
for key in ["Image", "Printou Project", "Video"] {
    precondition(bundle.localizedString(forKey: key, value: nil, table: "InfoPlist") == fields[key]!)
}
let title = String(localized: "Capture Area")
precondition(title == (expected == "en" ? "Capture Area" : "Capturar \u{e1}rea"))
SWIFT
swiftc probe.swift -o "$app/MacOS/Printou"
for list in en-US es-ES; do "$app/MacOS/Printou" en -AppleLanguages "($list)"; done
for list in pt-BR pt-PT fr-FR,pt-BR; do "$app/MacOS/Printou" pt-BR -AppleLanguages "($list)"; done
echo "PASS native language lookup"
