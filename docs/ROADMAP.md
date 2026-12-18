# Roadmap

## Planned

| Feature | Effort | Notes |
|---|---|---|
| Separate system and microphone audio tracks with independent volume controls | Large | Replace `SCRecordingOutput` with a custom `AVAssetWriter`. |
| Recover the active recording segment after a crash | Large | The same change enables fragmented MP4 using `movieFragmentInterval`. |
| Name saved colors in My Colors | Small | |
| Refresh the wallpaper when switching Spaces | Small | |
| Zoom the video timeline ruler | Small | |
| Notarization and a universal binary for Intel support | Pending | Notarization requires a paid developer account. |

## Available

- **Capture** — Select an area on a frozen screen, the full screen, a window or the previous area. Use a timer, preview vertical and horizontal scrolling captures, copy text with OCR, scan QR codes and detect links. Hide desktop icons and choose a custom wallpaper.
- **Recording** — Record videos or GIFs with optional system audio, microphone, camera, clicks, keystrokes and cursor. Set a countdown, pause, restart, hide an idle cursor or use Studio auto zoom. Printou warns you about low disk space and recovers interrupted recordings.
- **Image editor** — Annotate, crop, resize, apply backgrounds and presets, save colors, duplicate objects and print. Add multiple images to a growing canvas with ⌘I and ⇧⌘I. Save an editable `.printou` project.
- **Video editor** — Trim, split and remove segments, change resolution, mute audio, export MP4 or GIF and save the current frame as an image.
- **Language** — Follow the system language or choose English or Brazilian Portuguese in Settings.
- **Setup** — Use the bilingual DMG guide and the welcome screen to grant permissions, learn shortcuts, configure launch at login and choose a save folder.
- **Workflow** — Use Quick Access with Quick Look and context menus, search capture history, pin images with adjustable opacity and corners, lock them, automate actions with the URL API or take over macOS shortcuts ⇧⌘3, ⇧⌘4 and ⇧⌘5.

## Out of scope

Cloud storage, shareable links, accounts and third-party app integrations.
