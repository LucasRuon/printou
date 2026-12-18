"""Check the two public READMEs and roadmap from the repository root."""
from pathlib import Path
import re


def contains(text, *parts):
    for part in parts:
        assert part in text, part


en = Path("README.md").read_text()
pt = Path("README.pt-BR.md").read_text()
assert en.lstrip().startswith("[Portugu\u00eas](README.pt-BR.md)")
contains(en, "## Features", "**Capture**", "**Recording**", "**Image editor**",
         "**Video editor**", "## Installation", "## Default shortcuts", "## Build",
         "## Limitations", "## Contributing", "## License")
contains(en.split("## Features")[1].split("## ")[0], "English", "Brazilian Portuguese", "Settings")
assert "Interface em portugu\u00eas" not in en
print("PASS English readme")

assert pt.lstrip().startswith("[English](README.md)")
contains(pt, "## Recursos", "**Captura**", "**Grava\u00e7\u00e3o**", "**Editor de imagem**",
         "**Editor de v\u00eddeo**", "## Instala\u00e7\u00e3o", "## Atalhos padr\u00e3o",
         "## Compilar", "## Limita\u00e7\u00f5es", "## Contribuindo", "## Licen\u00e7a")
contains(pt.split("## Recursos")[1].split("## ")[0], "ingl\u00eas", "portugu\u00eas", "Ajustes")
assert "Interface em portugu\u00eas do Brasil." not in pt
for readme in (en, pt):
    contains(readme, "macOS 26", "Apple Silicon", "scripts/install.sh | bash",
             "xattr -dr com.apple.quarantine /Applications/Printou.app", ".sha256",
             "Read Me - Leia-me.txt", "printou://captureArea", "printou://recordScreen",
             "scripts/build.sh", "scripts/make-dmg.sh", "--selftest ", "--selftest-ui", "[MIT](LICENSE)")
    assert re.findall(r"^\| ⌃⇧(\d)", readme, re.M) == list("23456789")
print("PASS Portuguese readme")

images = Path("docs/imagens")
for file in ("destaque.jpg", "editor-video.jpg", "ajustes.png", "instalacao.png"):
    original, translated = images / file, images / "en" / file
    for readme, path in ((en, translated), (pt, original)):
        assert f'src="{path}"' in readme and path.stat().st_size > 1000, path
    assert translated.read_bytes() != original.read_bytes(), file
print("PASS screenshots")

roadmap = Path("docs/ROADMAP.md").read_text()
contains(roadmap, "## Planned", "## Available", "## Out of scope", "English", "Brazilian Portuguese")
assert "internationalization" not in roadmap.lower() and "Falta fazer" not in roadmap
print("PASS roadmap")

contains(en, "issues, commits, and pull requests in English", "\n## Release notes\n")
contains(pt, "\n## Release notes\n")
print("PASS contributions")
