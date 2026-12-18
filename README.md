[Português](README.pt-BR.md) · [Website](https://lucasruon.github.io/printou/?lang=en) · [Download](https://github.com/LucasRuon/printou/releases/latest)

<div align="center">

<img src="docs/imagens/icone.png" width="128" alt="Printou icon">

# Printou

**Capture, record and annotate your Mac screen with one shortcut.**

An open-source screenshot and screen recording app for macOS, built with Swift and SwiftUI.<br>
It lives in the menu bar and has no external dependencies.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-111?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-ff8a2a)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![Version 1.3.0](https://img.shields.io/badge/version-1.3.0-blue)
![MIT license](https://img.shields.io/badge/license-MIT-green)

</div>

<br>

<img src="docs/imagens/en/destaque.jpg" alt="Printou’s image editor with an arrow, numbered callouts and a highlighted chart on a screenshot">

> **Project status** — Printou is a personal project under active development. It has automated tests and a small user base. See [limitations](#limitations) and the [roadmap](docs/ROADMAP.md).

## Features

**Capture**
- Capture an area on a frozen screen, the full screen, a window with a background, padding and shadow, or the previous area. Set a timer for delayed captures.
- Take vertical and horizontal **scrolling screenshots** with a live preview of the stitched image.
- Copy text with multilingual **OCR**, read QR codes and detect links.
- Hide desktop icons and use a custom wallpaper.
- Optionally take over the macOS ⇧⌘3, ⇧⌘4 and ⇧⌘5 shortcuts.

**Recording**
- Record a selected area or the entire screen as MP4 video or a GIF.
- Choose system audio, microphone, camera and cursor visibility. Show clicks and keystrokes.
- Set options before recording, start a countdown, pause, resume or restart.
- Let **Studio** zoom automatically to follow the pointer and clicks.
- Get low disk space warnings and recover interrupted recordings.

**Image editor**
- Annotate with arrows, lines, rectangles, ellipses, pen, highlighter, text, counters and spotlights. Pixelate, blur, crop and resize.
- Apply backgrounds and gradients, save colors, duplicate objects and print.
- Combine images on a canvas that expands as you draw past the edges. Press ⌘I to add a file or ⇧⌘I to add a new screenshot.
- Save the original image and annotations together as an editable `.printou` project.

**Video editor**

<img src="docs/imagens/en/editor-video.jpg" width="720" align="right" alt="Video editor with cuts and Studio zoom tracks">



- Trim the beginning and end or **split and remove sections in the middle**. Press S to split or ⌫ to remove a segment. Change the resolution or mute audio.
- Export MP4, GIF or the current frame as an image. Studio zooms follow your cuts.

<br clear="all">

**More features**
- The interface supports English and Brazilian Portuguese. Printou follows your Mac’s language. To override it, choose **Settings › General › Language** and relaunch. Default filenames follow the language while custom patterns stay intact.
- The welcome screen walks you through permissions and shortcuts.
- Preview floating thumbnails with Quick Look in Quick Access and search capture history.
- Pin images on screen, adjust opacity, corners and shadow, or lock them to let clicks pass through.
- Enable the URL API in **Settings › Advanced** to run actions such as `printou://captureArea` and `printou://recordScreen`.

## Installation and updates

Requires **macOS 26 (Tahoe) or later** and **Apple Silicon (arm64)**.

### Terminal (recommended)

```bash
curl -fsSL --retry 3 https://raw.githubusercontent.com/LucasRuon/printou/main/scripts/install.sh | bash
```

Use the same command to install or update. The script looks for Printou in `/Applications`, then in `~/Applications`.

- **First install** — Downloads the latest release to `/Applications`.
- **Older installation** — Checks the new copy’s SHA-256 and signature before replacing the old copy in the same folder.
- **Same or newer version** — Keeps the valid installation without downloading the DMG or quitting the app.

Since 1.2.4, Printou releases use the same signing certificate. macOS permissions persist across updates for Screen Recording, System Audio, Microphone, Camera, Input Monitoring and Accessibility. When you first update from a version with a different signature, the installer clears Printou’s old permissions with `tccutil reset All app.printou.Printou`. macOS asks for each permission one last time as you use the corresponding feature.

To install a specific version, reinstall or downgrade, replace `| bash` with `| PRINTOU_VERSION=1.3.0 bash`.

### DMG

1. Download `Printou-<version>.dmg` from [Releases](../../releases).
2. Open the DMG and drag Printou to **Applications**. The included `Read Me - Leia-me.txt` has instructions in English and Portuguese.

<img src="docs/imagens/en/instalacao.png" width="560" alt="DMG window showing Printou, Applications and the first-launch guide">

3. The project has no paid developer account, so Apple **hasn’t notarized the app**. If macOS blocks the first launch after a browser download, verify the source and choose one of these options.
   - In Terminal, run `xattr -dr com.apple.quarantine /Applications/Printou.app`.
   - Open **System Settings › Privacy & Security**, scroll to the message about Printou and click **Open Anyway**.

### After installation

1. The **Welcome** screen helps you grant Screen Recording access, learn the shortcuts, set up launch at login and choose a save folder. Open it again from **Welcome…** in the menu bar.
2. Allow **Screen Recording** when macOS asks. **Microphone** and **Camera** access are optional. **Input Monitoring** is only needed to show keystrokes while recording.

Verify the download with the accompanying `.sha256` file by running `shasum -a 256 -c Printou-<version>.dmg.sha256`.

You can also [build from source](#build).

## Default shortcuts

<img src="docs/imagens/en/ajustes.png" width="420" align="right" alt="Printou Settings window">

| Shortcut | Action |
|---|---|
| ⌃⇧2 | All-in-One |
| ⌃⇧3 | Full screen |
| ⌃⇧4 | Area |
| ⌃⇧5 | Window |
| ⌃⇧6 | Previous area |
| ⌃⇧7 | OCR |
| ⌃⇧8 | Scrolling capture |
| ⌃⇧9 | Start or stop recording |

Customize these in **Settings › Shortcuts**. You can assign dozens of other actions, including recording a GIF, pinning, annotating and taking a timed capture.

<br clear="all">

## Build

```bash
git clone https://github.com/LucasRuon/printou.git
cd printou
./scripts/make-signing-cert.sh  # Once per keychain, create your local "Printou" certificate
./scripts/build.sh              # Create and sign build/Printou.app
./scripts/build.sh --install    # Also copy it to /Applications and open it
./scripts/make-dmg.sh           # Create build/Printou-<version>.dmg with an installer window
```

Requires Xcode 26 (Swift 6.2). Run `make-dmg.sh` from a graphical session. It briefly opens Finder to lay out the installer window. To change the background in `scripts/dmg/`, run `scripts/dmg/make-background.py` with Pillow installed.

The build script prefers a self-signed certificate named "Printou" in your Keychain. Run `scripts/make-signing-cert.sh <folder>` once to create one. The script saves `printou-assinatura.p12` and `printou-assinatura-senha.txt` in the folder you specify, which defaults to `~/Documents/Printou-assinatura`. Back up both files securely outside the repository.

Keep using the same certificate so permissions persist between local builds. A certificate you create has its own key, so switching between local and official builds can prompt you to grant permissions again. Without the "Printou" certificate, `build.sh` warns you and falls back to Apple Development, Developer ID Application or ad-hoc signing.

### Tests

The self-test runs without opening windows or requesting Screen Recording access. It covers scrolling screenshots, OCR, video and GIF export, Studio zoom, cuts, recording recovery and settings.

```bash
swift build
.build/debug/Printou --selftest /tmp/printou-selftest
```

The UI test opens windows and captures the screen for about two minutes. Run it from a graphical session with Screen Recording access granted to your terminal. Renaming the executable keeps the test settings separate from your app settings. Use `--so <substring>` to filter tests by name.

```bash
cp -f .build/debug/Printou .build/debug/PrintouTeste
.build/debug/PrintouTeste --selftest-ui /tmp/printou-selftest-ui
```

To test the website locally, install Playwright and PyYAML in a Python environment, run `python3 -m playwright install chromium`, then `python3 Tests/site-tests.py`. It stages the images in a temporary folder just as the Pages workflow does. Run `python3 Tests/docs-tests.py` and `bash Tests/docs-tests.sh` to check both READMEs.

## Limitations

- Printou runs on Apple Silicon only. Apple hasn’t notarized the app, and Gatekeeper doesn’t recognize its self-signed certificate. The Terminal installer removes the quarantine flag.
- macOS permissions persist across versions signed with the same certificate. The first update to the certificate introduced in 1.2.4 prompts you to grant permissions one last time.
- If the app crashes while recording, only finalized segments (before a pause) can be recovered. The current segment is usually lost.
- Fixed headers and content that loads during scrolling can affect scrolling screenshots.

## Contributing

Please write issues, commits, and pull requests in English. Write interface strings in English and include their translations in `Resources/pt-BR.lproj/Localizable.strings` in the same commit. Run the self-test and `bash Tests/strings-check.sh` before opening a PR. See the [roadmap](docs/ROADMAP.md) for planned work.

### Releases

Merging a change triggers the release workflow. On each PR, `.github/workflows/release.yml` runs the self-test and builds a DMG. If the PR changes the app or installer (`Sources/`, `Resources/`, `Package.swift`, build scripts, DMG or `install.sh`) and the version already has a release, the check fails. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`, or apply the `no-release` label if the DMG contents are unchanged.

When a merge to `main` brings an unreleased version, the workflow publishes the DMG, its `.sha256` file and `install.sh`. Release notes come from the `## Release notes` section of PRs merged since the last release. PRs without that section are omitted.

```markdown
## Release notes
- Window captures now include the window shadow.
```

## License and notices

[MIT](LICENSE). Printou is an independent project inspired by macOS screen capture apps and is unaffiliated with them. The code, icon and copy are original to this project. All trademarks belong to their respective owners.
