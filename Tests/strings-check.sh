#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
"""Compare the English literals used in Printou against the Portuguese strings table."""
import json
from pathlib import Path
import re
import subprocess
import sys
import unicodedata

catalog = Path("Resources/pt-BR.lproj/Localizable.strings")
translations = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", catalog]))
used = set()
errors = []
accent = re.compile("[\u00e3\u00f5\u00e7\u00e1\u00e9\u00ed\u00f3\u00fa\u00e2\u00ea\u00f4\u00e0]", re.I)
# Match literals before comments so a printou:// URL never ends the line.
tokens = re.compile(r'"((?:[^"\\]|\\.)*)"|//[^\n]*|/\*.*?\*/', re.S)
localized = re.compile(r'(?:String\s*\(\s*localized:|NSLocalizedString\s*\(|localizedString\s*\(\s*forKey:)\s*$')
swiftui = re.compile(r'\b(?:Text|Label|Button|Toggle|Picker|Section|TextField|Stepper|Menu|GroupBox|ContentUnavailableView|Link|help|navigationTitle|accessibilityLabel)\s*\(\s*$')
plain = re.compile(r'(?:\b(?:Note|HUD\.show|HUD\.error|row)\s*\(|(?<!\.)\b(?:labelWithString|placeholderString|prompt|text|message|title|withTitle|accessibilityDescription|NSLocalizedDescriptionKey|help):|\.(?:title|messageText|informativeText|toolTip|placeholderString|prompt|status|message|busy|accessibilityDescription|stringValue)\s*=)\s*$')
formats = re.compile(r'%(?:\d+\$)?[-+0-9.]*l*[a-zA-Z@%]')

for directory in ("Sources", "scripts", "Tests", ".github"):
    for path in sorted(Path(directory).rglob("*")):
        if not path.is_file() or path.suffix in (".png", ".jpg", ".pyc"):
            continue
        try:
            text = path.read_text()
        except UnicodeDecodeError:
            continue
        if path == Path("scripts/dmg/Read Me - Leia-me.txt"):
            text = text.partition("-" * 72)[0]
        for number, line in enumerate(text.splitlines(), 1):
            if path.name == "SelfTest.swift":
                line = line.replace("A\u00e7\u00e3o, aten\u00e7\u00e3o e cora\u00e7\u00e3o: 2026", "").replace('r.text.contains("aten\u00e7\u00e3o")', "")
            if accent.search(unicodedata.normalize("NFC", line)):
                errors.append(f"{path}:{number}: unexpected accent: {line.strip()}")
        if path.suffix != ".swift" or directory != "Sources" or path.name in {"SelfTest.swift", "SelfTestUI.swift"}:
            continue
        for match in tokens.finditer(text):
            raw = match[1]
            if not raw:
                continue
            prefix = text[max(0,match.start()-160):match.start()]
            if not (localized.search(prefix) or swiftui.search(prefix) or plain.search(prefix)):
                continue
            # Numeric readouts and unit-only labels have no translatable words.
            if not localized.search(prefix) and not re.search(r'[a-zA-Z]', re.sub(r'\\\((?:[^()]|\([^()]*\))*\)|\b(?:pt|fps|px)\b', '', raw)):
                continue
            number = text.count("\n", 0, match.start()) + 1
            if plain.search(prefix):
                errors.append(f"{path}:{number}: use String(localized:) for {raw}")
            if r'\(' in raw:
                errors.append(f"{path}:{number}: use a localized format string for {raw}")
                continue
            key = json.loads('"' + raw + '"')
            used.add(key)
            if not translations.get(key, "").strip():
                errors.append(f"{path}:{number}: missing translation for {key}")

for key in sorted(translations.keys() - used):
    errors.append(f"{catalog}: unused translation for {key}")
for key, value in translations.items():
    if formats.findall(key) != formats.findall(value):
        errors.append(f"{catalog}: different format specifiers for {key}")
if errors:
    print(*errors, sep="\n", file=sys.stderr)
    sys.exit(1)
print(f"PASS {len(used)} localized strings")
PY
