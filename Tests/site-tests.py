"""Run with Python, Playwright (Chromium) and PyYAML from the repository root."""
import os
import subprocess
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from shutil import copytree
from tempfile import TemporaryDirectory
from threading import Thread

from playwright.sync_api import sync_playwright
import yaml

REPO = "https://github.com/LucasRuon/printou"
IMAGES = ["destaque.jpg", "editor-video.jpg", "instalacao.png", "ajustes.png"]
COMMAND = "curl -fsSL --retry 3 https://raw.githubusercontent.com/LucasRuon/printou/main/scripts/install.sh | bash"


def check_page(page, lang):
    assert page.locator("html").get_attribute("lang") == lang
    terms = {
        "en": ["Printou", "shortcut", "Download for Mac", "Features", "Capture", "Recording",
               "Image editor", "Video editor", "Quick Access", "Installation", COMMAND, "DMG",
               "System Settings › Privacy & Security › Open Anyway", "Screen Recording",
               "Default shortcuts", "Requirements", "macOS 26+", "Apple Silicon"],
        "pt-BR": ["Printou", "atalho", "Baixar para Mac", "Recursos", "Captura", "Grava\u00e7\u00e3o",
                  "Editor de imagem", "Editor de v\u00eddeo", "Acesso r\u00e1pido", "Instala\u00e7\u00e3o",
                  COMMAND, "DMG", "Ajustes do Sistema › Privacidade e Seguran\u00e7a › Abrir Mesmo Assim",
                  "Grava\u00e7\u00e3o de Tela", "Atalhos padr\u00e3o", "Requisitos", "macOS 26+", "Apple Silicon"],
    }
    text = " ".join(page.locator("main").inner_text().split())
    rest = text
    for term in terms[lang]:
        assert term in rest, term
        rest = rest.split(term, 1)[1]
    assert "xattr -dr com.apple.quarantine /Applications/Printou.app" in text
    for key in range(2, 10):
        assert f"⌃⇧{key}" in text.replace(" ", "")
    assert page.get_by_role("link", name=terms[lang][2]).get_attribute("href") == REPO + "/releases/latest"
    assert page.locator("footer a").evaluate_all("links => links.map(a => a.href)") == [REPO, REPO + "/blob/main/LICENSE"]
    assert page.locator("main").evaluate("""main => {
        const heading = main.querySelector('h1'), shot = main.querySelector('img');
        const download = main.querySelector('a[href$="releases/latest"]');
        return !!(heading.compareDocumentPosition(shot) & Node.DOCUMENT_POSITION_FOLLOWING)
            && !!(shot.compareDocumentPosition(download) & Node.DOCUMENT_POSITION_FOLLOWING);
    }""")
    images = page.locator("main img")
    assert images.count() == 4
    for image, file in zip(images.all(), IMAGES):
        assert image.get_attribute("src") == ("images/en/" if lang == "en" else "images/") + file
        assert image.get_attribute("alt") and image.is_visible()
        image.evaluate("img => img.decode()")


def page_strings(page):
    # Include headings, navigation, labels, paragraphs and image descriptions.
    return page.evaluate("""() => {
        const strings = [document.title, document.querySelector('meta[name="description"]').content];
        for (const node of document.querySelectorAll("body *")) {
            if (node.alt) strings.push(node.alt);
            for (const child of node.childNodes) {
                if (child.nodeType === Node.TEXT_NODE && child.textContent.trim())
                    strings.push(child.textContent.trim());
            }
        }
        return strings;
    }""")


def test_browser(browser, url):
    for locale, expected in [("pt-BR", "pt-BR"), ("pt-PT", "pt-BR"), ("es", "en"), ("en-GB", "en")]:
        page = browser.new_page(locale=locale)
        assert page.goto(url).status == 200
        check_page(page, expected)
        page.close()
    print("PASS content")
    print("PASS browser languages")

    page = browser.new_page(locale="en-GB")
    page.goto(url)
    english = page_strings(page)
    fixed = {"Printou", "EN", "/", "PT", "GitHub", COMMAND,
             "xattr -dr com.apple.quarantine /Applications/Printou.app",
             "macOS 26+ \u00a0·\u00a0 Apple Silicon (arm64)"}
    fixed.update(f"⌃⇧{n}" for n in range(2, 10))
    page.evaluate("window.marker = 42; window.scrollTo(0, 500)")
    for code, lang in [("PT", "pt-BR"), ("EN", "en"), ("PT", "pt-BR")]:
        page.get_by_role("button", name=code, exact=True).click()
        check_page(page, lang)
        assert page.evaluate("window.marker === 42 && scrollY === 500")
        if code == "EN":
            assert page_strings(page) == english
        else:
            portuguese = page_strings(page)
            assert len(portuguese) == len(english)
            assert set(portuguese).intersection(english) <= fixed
    for language in ("EN", "PT"):
        page.evaluate("window.scrollTo(0, document.body.scrollHeight)")
        position = page.evaluate("scrollY")
        page.get_by_role("button", name=language, exact=True).click()
        check_page(page, "en" if language == "EN" else "pt-BR")
        assert page.evaluate("scrollY") == position
    print("PASS switch")
    assert page.evaluate("localStorage.length") > 0
    page.goto(url)
    check_page(page, "pt-BR")
    print("PASS persistence")

    page.goto(url + "?lang=en")
    check_page(page, "en")
    page.get_by_role("button", name="EN", exact=True).click()
    page.goto(url + "?lang=pt")
    check_page(page, "pt-BR")
    page.get_by_role("button", name="PT", exact=True).click()
    page.goto(url + "?lang=de")
    check_page(page, "en")
    page.close()
    page = browser.new_page(locale="pt-PT")
    page.add_init_script("Object.defineProperty(window, 'localStorage', {get() {throw new Error()}})")
    page.goto(url + "?lang=de")
    check_page(page, "pt-BR")
    page.get_by_role("button", name="EN", exact=True).click()
    check_page(page, "en")
    page.close()
    print("PASS query")

    page = browser.new_page(locale="pt-BR", java_script_enabled=False)
    page.goto(url + "?lang=pt")
    check_page(page, "en")
    page.close()
    print("PASS no JavaScript")

    page = browser.new_page()
    for language in ("en", "pt"):
        page.goto(url + "?lang=" + language)
        for width in (375, 390, 414, 540, 640, 641, 768, 820, 900, 901, 960, 1024, 1280, 1440):
            page.set_viewport_size({"width": width, "height": 740})
            assert page.evaluate("document.documentElement.scrollWidth <= innerWidth"), (language, width)
            check_page(page, "en" if language == "en" else "pt-BR")
    print("PASS responsive images")
    assert page.goto(url + "missing").status == 404


def check_deployment(url, root):
    workflow = yaml.load(Path(".github/workflows/pages.yml").read_text(), Loader=yaml.BaseLoader)
    push = workflow["on"]["push"]
    assert push["branches"] == ["main"] and "site/**" in push["paths"]
    assert "workflow_dispatch" in workflow["on"]
    assert workflow["permissions"]["pages"] == workflow["permissions"]["id-token"] == "write"
    assert workflow["concurrency"]["group"]
    steps = workflow["jobs"]["deploy"]["steps"]
    upload = next(i for i, step in enumerate(steps) if step.get("uses", "").startswith("actions/upload-pages-artifact@"))
    deploy = next(i for i, step in enumerate(steps) if step.get("uses", "").startswith("actions/deploy-pages@"))
    assert upload < deploy and steps[upload]["with"]["path"] == "site"
    assert any("cp -R docs/imagens site/images" in step.get("run", "") for step in steps[:upload])
    assert workflow["jobs"]["deploy"]["if"] == "github.ref == 'refs/heads/main'"
    verify = steps[deploy + 1]
    assert verify["env"]["URL"] == "${{ steps.pages.outputs.page_url }}"
    assert 'bash Tests/verify-pages.sh "$URL"' in verify["run"]

    artifact = root.parent / "artifact"
    copytree(root, artifact)

    def published():
        return subprocess.run(["bash", "Tests/verify-pages.sh", url, artifact],
                              env={**os.environ, "GITHUB_SHA": "test"}, capture_output=True).returncode == 0

    assert published()
    for relative in ("index.html", "style.css", "language.js", "images/en/ajustes.png"):
        asset = root / relative
        current = asset.read_bytes()
        asset.write_bytes(b"old revision")
        assert not published(), relative
        asset.write_bytes(current)
    (root / "language.js").unlink()
    assert not published()
    print("PASS deployment")


class QuietHandler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


with TemporaryDirectory() as folder, sync_playwright() as playwright:
    root = Path(folder) / "printou"
    copytree("site", root)
    copytree("docs/imagens", root / "images")
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(QuietHandler, directory=folder)) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        browser = playwright.chromium.launch(headless=True)
        try:
            url = f"http://127.0.0.1:{server.server_port}/printou/"
            test_browser(browser, url)
            check_deployment(url, root)
        finally:
            browser.close()
            server.shutdown()
