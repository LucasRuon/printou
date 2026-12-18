import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Actions to perform after taking a screenshot.
struct AfterCapture {
    var quickAccess = false
    var copy = false
    var save = false
    var annotate = false
    var pin = false

    static var fromSettings: AfterCapture {
        let s = Settings.shared
        return AfterCapture(quickAccess: s.showQuickAccess, copy: s.copyToClipboard, save: s.saveToFile,
                            annotate: s.afterShotAnnotate, pin: s.afterShotPin)
    }
}

/// Coordinate selection, capture and delivery to a file, the clipboard or Quick Access.
@MainActor
final class CaptureCoordinator {
    static let shared = CaptureCoordinator()

    private var busy = false
    /// Start timing at the shortcut event, after menu dismissal, or when calling `perform`.
    private var actionStart: TimeInterval?
    private var pendingImageHandler: ((CGImage?, CGFloat) -> Void)?
    /// Last capture for reopening, pinning or annotating.
    private(set) var lastItem: CaptureItem?

    var lastArea: (displayID: CGDirectDisplayID, rect: CGRect)? {
        get {
            let d = UserDefaults.standard
            guard let id = d.object(forKey: "lastAreaDisplay") as? UInt32,
                  let s = d.string(forKey: "lastAreaRect") else { return nil }
            return (id, NSRectFromString(s))
        }
        set {
            UserDefaults.standard.set(newValue?.displayID, forKey: "lastAreaDisplay")
            UserDefaults.standard.set(newValue.map { NSStringFromRect($0.rect) }, forKey: "lastAreaRect")
        }
    }

    func perform(_ action: HotkeyAction) {
        actionStart = HotKeyCenter.shared.pressTime ?? ProcessInfo.processInfo.systemUptime
        defer { actionStart = nil }
        let s = Settings.shared
        switch action {
        case .allInOne: captureArea(purpose: .allInOne)
        case .toggleDesktopIcons: DesktopIcons.toggle()
        case .openCaptureHistory: HistoryWindowController.show()
        case .restoreLastCapture: restoreLastCapture()
        case .captureArea: captureArea()
        case .capturePreviousArea: capturePreviousArea()
        case .captureFullscreen: captureArea(pickScreen: true)
        case .captureWindow: captureArea(startInWindowMode: true)
        case .selfTimer: captureFullscreen(delay: s.selfTimerSeconds)
        case .captureAreaCopy: captureArea(after: AfterCapture(copy: true))
        case .captureAreaSave: captureArea(after: AfterCapture(save: true))
        case .captureAreaAnnotate: captureArea(after: AfterCapture(annotate: true))
        case .captureAreaPin: captureArea(after: AfterCapture(pin: true))
        case .recordScreen: RecordingController.shared.toggle(gif: false)
        case .recordGIF: RecordingController.shared.toggle(gif: true)
        case .pauseRecording: RecordingController.shared.togglePause()
        case .restartRecording: RecordingController.shared.restart()
        case .toggleCamera:
            if RecordingController.shared.isRecording {
                RecordingController.shared.toggleCamera()
            } else {
                s.recordCamera.toggle()
                HUD.show(s.recordCamera ? String(localized: "Camera enabled for recordings") : String(localized: "Camera disabled for recordings"), symbol: "video")
            }
        case .scrollingCapture: captureArea(purpose: .scrolling)
        case .captureText: captureArea(purpose: .text(lineBreaks: nil))
        case .captureTextWithBreaks: captureArea(purpose: .text(lineBreaks: true))
        case .captureTextWithoutBreaks: captureArea(purpose: .text(lineBreaks: false))
        case .toggleOverlays: QuickAccess.shared.toggleVisibility()
        case .saveAllOverlays: QuickAccess.shared.saveAll()
        case .closeAllOverlays: QuickAccess.shared.closeAll()
        case .pinChooseImage: pinChosenImage()
        case .pinClipboard: AppDelegate.pinFromClipboard()
        case .togglePins: PinWindow.toggleAll()
        case .closeAllPins: PinWindow.closeAll()
        case .pinLastCapture:
            guard let item = lastImageItem() else { return }
            PinWindow.show(image: item.image!, scale: item.scale, fileURL: item.fileURL)
        case .annotateOpenFile: EditorWindowController.openWithPanel()
        case .annotateClipboard: annotateClipboard()
        case .annotateLastCapture:
            guard let item = lastImageItem() else { return }
            EditorWindowController.open(item: item)
        }
    }

    // MARK: Capture flows

    /// Use `imageHandler` to return the image directly, e.g. to add it to an open editor.
    func captureArea(purpose: SelectionPurpose = .screenshot, startInWindowMode: Bool = false, pickScreen: Bool = false,
                     after: AfterCapture? = nil,
                     imageHandler: ((CGImage?, CGFloat) -> Void)? = nil) {
        guard !busy, Permissions.ensureScreenCapture() else { imageHandler?(nil, 1); return }
        let start = actionStart ?? ProcessInfo.processInfo.systemUptime
        pendingImageHandler = imageHandler
        busy = true
        Task {
            let taskStart = ProcessInfo.processInfo.systemUptime
            defer {
                busy = false
                pendingImageHandler?(nil, 1)
                pendingImageHandler = nil
            }
            let s = Settings.shared
            let freeze = s.freezeScreen
            let showCursor = purpose == .screenshot && s.showCursorOnScreenshots
            let hidIcons = await DesktopIcons.hideForCapture()
            defer { if hidIcons { DesktopIcons.restoreAfterCapture() } }
            do {
                let content = try await ScreenCapture.content()
                let contentEnd = ProcessInfo.processInfo.systemUptime
                let cursor = freeze && showCursor ? CaptureCursor.current() : nil
                // Take snapshots off the main thread while fetching the window list.
                let screens = NSScreen.screens, photosStart = ProcessInfo.processInfo.systemUptime
                async let photos = ScreenCapture.snapshotAll(screens: screens, content: content)
                let windows = purpose.allowsWindowMode && !pickScreen ? ScreenCapture.onScreenWindows(in: content) : []
                let snapshots = try await photos
                let timing = SelectorTiming(start: start, photosMs: CaptureLog.ms(since: photosStart), taskStart: taskStart,
                                            contentEnd: contentEnd, photosEnd: ProcessInfo.processInfo.systemUptime)
                let remember = (purpose == .allInOne && s.allInOneRemember) || (purpose == .record && s.recRememberSelection)
                let session = SelectionSession(snapshots: snapshots, windows: windows, purpose: purpose,
                                               startInWindowMode: startInWindowMode, freeze: freeze,
                                               initialSelection: remember ? lastArea : nil, pickScreen: pickScreen,
                                               timing: timing)
                guard let result = await session.run() else { return }
                try await handle(result, purpose: purpose, content: content, after: after,
                                 freeze: freeze, cursor: cursor, showCursor: showCursor)
            } catch {
                HUD.error(error.localizedDescription)
            }
        }
    }

    func captureFullscreen(delay: Int = 0) {
        guard !busy, Permissions.ensureScreenCapture() else { return }
        busy = true
        Task {
            defer { busy = false }
            await Countdown.run(seconds: delay)
            let hidIcons = await DesktopIcons.hideForCapture()
            defer { if hidIcons { DesktopIcons.restoreAfterCapture() } }
            do {
                let screen = NSScreen.withMouse()
                let content = try await ScreenCapture.content()
                let image = try await ScreenCapture.snapshot(screen: screen, content: content,
                                                             showsCursor: Settings.shared.showCursorOnScreenshots)
                deliver(image, scale: CGFloat(image.width) / screen.frame.width)
            } catch {
                HUD.error(error.localizedDescription)
            }
        }
    }

    func capturePreviousArea() {
        guard let last = lastArea, let screen = NSScreen.with(displayID: last.displayID) else {
            HUD.show(String(localized: "No previous area yet. Select one first."), symbol: "info.circle.fill")
            captureArea()
            return
        }
        guard !busy, Permissions.ensureScreenCapture() else { return }
        busy = true
        Task {
            defer { busy = false }
            let hidIcons = await DesktopIcons.hideForCapture()
            defer { if hidIcons { DesktopIcons.restoreAfterCapture() } }
            do {
                let content = try await ScreenCapture.content()
                let rect = last.rect.intersection(CGRect(origin: .zero, size: screen.frame.size))
                let image = try await ScreenCapture.snapshot(screen: screen, content: content, sourceRect: rect)
                deliver(image, scale: CGFloat(image.width) / rect.width)
            } catch {
                HUD.error(error.localizedDescription)
            }
        }
    }

    private func handle(_ result: SelectionResult, purpose: SelectionPurpose, content: SCShareableContent,
                        after: AfterCapture?, freeze: Bool, cursor: CaptureCursor?, showCursor: Bool) async throws {
        func selectedImage(_ snap: ScreenSnapshot, _ rect: CGRect? = nil) async throws -> (CGImage, CGFloat) {
            let image = try await ScreenCapture.selectionImage(initial: snap.image, frame: snap.screen.cgFrame,
                                                               freeze: freeze, rect: rect, cursor: cursor) { sourceRect in
                try await Task.sleep(for: .milliseconds(80)) // wait for the selector to disappear
                return try await ScreenCapture.snapshot(screen: snap.screen, content: content, sourceRect: sourceRect,
                                                        showsCursor: sourceRect == nil && showCursor)
            }
            return (image, freeze ? snap.scale : CGFloat(image.width) / (rect?.width ?? snap.screen.frame.width))
        }

        switch result {
        case let .area(snap, rect):
            lastArea = (snap.screen.displayID, rect)
            switch purpose {
            case .screenshot:
                let (image, scale) = try await selectedImage(snap, rect)
                deliver(image, scale: scale, after: after)
            case let .text(lineBreaks):
                let (image, _) = try await selectedImage(snap, rect)
                await TextRecognizer.recognizeAndCopy(image, keepLineBreaks: lineBreaks ?? Settings.shared.ocrKeepLineBreaks)
            case .record:
                RecordingController.shared.prepare(screen: snap.screen, rect: rect)
            case .scrolling:
                ScrollingCaptureSession(screen: snap.screen, rect: rect).start()
            case .allInOne:
                let (image, scale) = try await selectedImage(snap, rect)
                AllInOneBar.show(screen: snap.screen, rect: rect, image: image, scale: scale, content: content,
                                  frozen: freeze ? snap.image : nil)
            }
        case let .window(info, snap, transparent):
            if freeze && info.isPanel {
                let (image, scale) = try await selectedImage(snap, info.visibleRect(on: snap.screen.cgFrame))
                deliver(image, scale: scale, after: after, skipBackground: transparent)
                return
            }
            // The window may have closed during selection.
            let current = try await ScreenCapture.content()
            var (image, scale) = try await ScreenCapture.windowImage(id: info.id, content: current, shadow: Settings.shared.windowShadow)
            if !transparent {
                image = WindowBackdrop.compose(image, scale: scale, screen: snap.screen) ?? image
            }
            deliver(image, scale: scale, after: after, skipBackground: transparent)
        case let .fullscreen(snap):
            switch purpose {
            case .record:
                RecordingController.shared.prepare(screen: snap.screen, rect: nil)
            default:
                let (image, scale) = try await selectedImage(snap)
                deliver(image, scale: scale, after: after)
            }
        }
    }

    // MARK: Output

    /// Apply the After Capture settings or the explicit `after` override.
    func deliver(_ raw: CGImage, scale rawScale: CGFloat, after: AfterCapture? = nil, skipBackground: Bool? = nil) {
        if let handler = pendingImageHandler {
            pendingImageHandler = nil
            Sound.shutter()
            handler(raw, rawScale)
            return
        }
        let (image, scale) = ImagePostProcess.apply(raw, scale: rawScale, skipBackground: skipBackground)
        let a = after ?? .fromSettings
        Sound.shutter()
        do {
            let name = a.save ? Output.askName(suggested: Output.baseName()) : nil
            let url = try Output.write(image, scale: scale, toUserFolder: a.save, name: name)
            if a.save { History.add(url) }
            let item = CaptureItem(kind: .image, image: image, fileURL: url, scale: scale, isInUserFolder: a.save)
            lastItem = item
            if a.copy { Output.copyToPasteboard(image, scale: scale, fileURL: url) }
            if a.pin { PinWindow.show(image: image, scale: scale, fileURL: url) }
            if a.annotate { EditorWindowController.open(item: item) }
            if a.quickAccess {
                QuickAccess.shared.show(item)
            } else if !a.annotate, !a.pin {
                HUD.show(a.copy ? (a.save ? String(localized: "Copied and saved") : String(localized: "Screenshot copied")) : (a.save ? String(localized: "Screenshot saved") : String(localized: "Screenshot taken")))
            }
        } catch {
            HUD.error(String(format: String(localized: "Couldn’t save: %@"), error.localizedDescription))
        }
    }

    func deliverVideo(_ url: URL, scale: CGFloat, asGIF: Bool = false) async {
        let s = Settings.shared
        var fileURL = url
        var kind = CaptureItem.Kind.video
        let thumb = await VideoThumbnail.make(for: url)
        if asGIF {
            let gif = url.deletingPathExtension().appendingPathExtension("gif")
            do {
                HUD.show(String(localized: "Creating GIF…"), symbol: "hourglass")
                try await GIFExporter.export(video: url, to: gif, fps: Double(s.gifFPS), maxWidth: CGFloat(s.gifWidth))
                try? FileManager.default.removeItem(at: url)
                fileURL = gif
                kind = .gif
            } catch {
                HUD.error(String(format: String(localized: "Couldn’t create the GIF. Kept the video: %@"), error.localizedDescription))
            }
        }
        if s.afterRecSave, let moved = try? Output.moveToUserFolder(fileURL) {
            fileURL = moved
            History.add(moved)
        }
        let item = CaptureItem(kind: kind, image: thumb, fileURL: fileURL, scale: scale, isInUserFolder: s.afterRecSave)
        lastItem = item
        if s.afterRecCopy { Output.copyFileToPasteboard(fileURL) }
        if s.afterRecEditor, kind == .video { VideoEditorWindowController.open(item: item) }
        if s.afterRecQuickAccess {
            QuickAccess.shared.show(item)
        } else if !s.afterRecEditor {
            HUD.show(kind == .gif ? String(localized: "GIF saved") : String(localized: "Recording saved"))
        }
    }

    // MARK: Helpers

    private func lastImageItem() -> CaptureItem? {
        if let item = lastItem, item.kind == .image, item.image != nil { return item }
        guard let url = History.recent.first(where: { ["png", "jpg", "jpeg", "heic"].contains($0.pathExtension.lowercased()) }),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            HUD.show(String(localized: "No recent captures"), symbol: "info.circle.fill")
            return nil
        }
        return CaptureItem(kind: .image, image: img, fileURL: url, scale: 2, isInUserFolder: true)
    }

    private func restoreLastCapture() {
        if let item = lastItem {
            QuickAccess.shared.show(item)
        } else if let url = History.recent.first {
            AppDelegate.openFile(url, showQuickAccess: true)
        } else {
            HUD.show(String(localized: "No recent captures"), symbol: "info.circle.fill")
        }
    }

    private func pinChosenImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url,
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return }
        PinWindow.show(image: img, scale: NSScreen.withMouse().backingScaleFactor, fileURL: url)
    }

    private func annotateClipboard() {
        guard let image = NSImage(pasteboard: .general),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            HUD.error(String(localized: "No image on the clipboard"))
            return
        }
        let scale = max(1, CGFloat(cg.width) / max(1, image.size.width))
        guard let url = try? Output.write(cg, scale: scale, toUserFolder: false) else { return }
        EditorWindowController.open(item: CaptureItem(kind: .image, image: cg, fileURL: url, scale: scale, isInUserFolder: false))
    }
}
