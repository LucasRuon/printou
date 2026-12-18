import AppKit
import Combine
import ImageIO

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let statusMenu = NSMenu()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusMenu.delegate = self
        updateStatusItem()

        // A second instance can launch before the previous one releases its global shortcuts.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--relaunch-from"), i + 1 < args.count,
           let pid = Int32(args[i + 1]), let previous = NSRunningApplication(processIdentifier: pid),
           previous.bundleURL == Bundle.main.bundleURL, !previous.isTerminated {
            Task {
                for _ in 0..<100 where !previous.isTerminated { try? await Task.sleep(for: .milliseconds(50)) }
                registerHotkeys()
            }
        } else {
            registerHotkeys()
        }
        SelectionSession.warmUp()
        Settings.shared.$hotkeys.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.registerHotkeys() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .hotkeysNeedRegistration)
            .sink { [weak self] _ in self?.registerHotkeys() }
            .store(in: &cancellables)
        RecordingController.shared.onStateChange = { [weak self] in self?.updateStatusItem() }
        Settings.shared.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.statusItem.isVisible = Settings.shared.showMenuBarIcon || RecordingController.shared.isRecording }
            .store(in: &cancellables)

        Output.cleanTempFolder()
        RecordingRecovery.offerRecovery()

        // Command line: --open <file>, --quick-access <file>, --settings, --welcome
        for (flag, quick) in [("--open", false), ("--quick-access", true)] {
            if let i = args.firstIndex(of: flag), i + 1 < args.count {
                Self.openFile(URL(fileURLWithPath: args[i + 1]), showQuickAccess: quick)
            }
        }
        if args.contains("--settings") { SettingsWindowController.show() }
        if args.contains("--demo-all-in-one") {
            // Demo with a synthetic image to avoid capturing the screen.
            let screen = NSScreen.screens[0]
            let w = Int(screen.frame.width * screen.backingScaleFactor), h = Int(screen.frame.height * screen.backingScaleFactor)
            if let ctx = makeTopLeftContext(width: w, height: h) {
                Backgrounds.fill(.sunset, rect: CGRect(x: 0, y: 0, width: w, height: h), in: ctx, screen: nil)
                if let frozen = ctx.makeImage() {
                    let rect = CGRect(x: screen.frame.width / 2 - 250, y: 200, width: 500, height: 300)
                    AllInOneBar.show(screen: screen, rect: rect, image: frozen, scale: screen.backingScaleFactor, content: nil, frozen: frozen)
                }
            }
        }

        // Welcome requests permission on first launch. Otherwise ask here just once.
        if args.contains("--welcome") || Welcome.shouldShow() {
            WelcomeWindowController.show()
        } else if !UserDefaults.standard.bool(forKey: "askedScreenCapture"), !Permissions.hasScreenCapture {
            UserDefaults.standard.set(true, forKey: "askedScreenCapture")
            CGRequestScreenCaptureAccess()
        }
    }

    /// Open With and drops on the Dock icon route images and videos to their respective editors.
    func application(_ sender: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.scheme == "printou" {
                handleURLScheme(url)
            } else {
                Self.openFile(url, showQuickAccess: false)
            }
        }
    }

    /// printou://captureArea, printou://recordScreen… (action names in Shortcuts).
    private func handleURLScheme(_ url: URL) {
        guard Settings.shared.urlSchemeAPI else {
            HUD.error(String(localized: "The URL API is off (Settings › Advanced)"))
            return
        }
        let name = url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let action = HotkeyAction.allCases.first(where: { $0.rawValue.lowercased() == name.lowercased() }) {
            CaptureCoordinator.shared.perform(action)
        } else if name.lowercased() == "settings" {
            SettingsWindowController.show()
        } else {
            HUD.error(String(format: String(localized: "Unknown action: %@"), name))
        }
    }

    static func openFile(_ url: URL, showQuickAccess: Bool) {
        let videoExtensions = ["mp4", "mov", "m4v"]
        if videoExtensions.contains(url.pathExtension.lowercased()) {
            Task {
                let thumb = await VideoThumbnail.make(for: url)
                let item = CaptureItem(kind: .video, image: thumb, fileURL: url, scale: 2, isInUserFolder: true)
                if showQuickAccess { QuickAccess.shared.show(item) } else { VideoEditorWindowController.open(item: item) }
            }
        } else if showQuickAccess {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return }
            QuickAccess.shared.show(CaptureItem(kind: .image, image: img, fileURL: url, scale: 2, isInUserFolder: true))
        } else {
            EditorWindowController.open(fileURL: url)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { SettingsWindowController.show() }
        return true
    }

    // MARK: Shortcuts

    private func registerHotkeys() {
        HotKeyCenter.shared.unregisterAll()
        var failed: [String] = []
        for action in HotkeyAction.allCases {
            guard let hk = Settings.shared.hotkeys[action] else { continue }
            let ok = HotKeyCenter.shared.register(id: action.carbonID, hotkey: hk) {
                CaptureCoordinator.shared.perform(action)
            }
            if !ok { failed.append("\(action.title) (\(hk.display))") }
        }
        if !failed.isEmpty {
            HUD.error(String(format: String(localized: "Shortcut already in use by another app: %@"), failed.joined(separator: ", ")))
        }
    }

    // MARK: Menu bar

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let recorder = RecordingController.shared
        if recorder.isRecording {
            let image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: String(localized: "Stop Recording"))
            button.image = image?.withSymbolConfiguration(.init(paletteColors: [.systemRed]))
            button.title = Settings.shared.recTimeInMenuBar ? " \(recorder.elapsedText)" : ""
            button.imagePosition = .imageLeading
            statusItem.isVisible = true
            statusItem.menu = nil
            button.target = self
            button.action = #selector(stopRecording)
        } else {
            button.image = BrandMark.statusBarImage()
            button.title = ""
            button.action = nil
            statusItem.menu = statusMenu
            statusItem.isVisible = Settings.shared.showMenuBarIcon
        }
    }

    @objc private func stopRecording() { RecordingController.shared.stop() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        menu.removeAllItems()

        menu.addItem(Self.action(.allInOne, symbol: "1.circle"))
        menu.addItem(Self.action(.captureArea, symbol: "viewfinder"))
        menu.addItem(Self.action(.capturePreviousArea, symbol: "arrow.counterclockwise"))
        menu.addItem(Self.action(.captureFullscreen, symbol: "display"))
        menu.addItem(Self.action(.captureWindow, symbol: "macwindow"))
        menu.addItem(Self.action(.scrollingCapture, symbol: "arrow.down"))
        menu.addItem(Self.action(.selfTimer, symbol: "timer"))
        menu.addItem(Self.action(.captureText, symbol: "textformat"))
        menu.addItem(Self.action(.recordScreen, symbol: "video"))
        menu.addItem(.separator())
        let icons = Self.action(.toggleDesktopIcons, symbol: "eye.slash")
        icons.title = String(localized: "Hide Desktop Icons")
        menu.addItem(icons)
        menu.addItem(.separator())
        let open = Self.action(.annotateOpenFile, symbol: "pencil.and.outline")
        open.title = String(localized: "Open…")
        menu.addItem(open)
        let clip = Self.action(.annotateClipboard, symbol: "doc.on.clipboard")
        clip.title = String(localized: "Open from Clipboard")
        menu.addItem(clip)
        let pin = Self.action(.pinChooseImage, symbol: "pin")
        pin.title = String(localized: "Pin to Screen…")
        menu.addItem(pin)
        menu.addItem(.separator())

        let history = Self.action(.openCaptureHistory, symbol: "clock.arrow.circlepath")
        history.title = String(localized: "Capture History…")
        menu.addItem(history)
        if PinWindow.hasLocked {
            menu.addItem(ClosureMenuItem(title: String(localized: "Unlock Pinned Images"), symbol: "lock.open") { PinWindow.unlockAll() })
        }
        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem(title: String(localized: "Welcome…"), symbol: nil) { WelcomeWindowController.show() })
        menu.addItem(ClosureMenuItem(title: String(localized: "About Printou…"), symbol: nil) {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.orderFrontStandardAboutPanel(nil)
        })
        let settings = ClosureMenuItem(title: String(localized: "Settings…"), symbol: nil) { SettingsWindowController.show() }
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    static func action(_ a: HotkeyAction, symbol: String) -> NSMenuItem {
        var title = a.title
        if a == .recordScreen { title = RecordingController.shared.isRecording ? String(localized: "Stop Recording") : String(localized: "Record Screen") }
        if a == .captureText { title = String(localized: "Capture Text (OCR)") }
        let item = ClosureMenuItem(title: title, symbol: symbol) {
            CaptureCoordinator.shared.perform(a) // the item already waits for the menu to disappear
        }
        if let hk = Settings.shared.hotkeys[a], !hk.menuKeyEquivalent.isEmpty {
            item.keyEquivalent = hk.menuKeyEquivalent
            item.keyEquivalentModifierMask = hk.cocoaModifiers
        }
        return item
    }

    static func pinFromClipboard() {
        let pb = NSPasteboard.general
        guard let image = NSImage(pasteboard: pb),
              let rep = image.representations.first,
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            HUD.error(String(localized: "No image on the clipboard"))
            return
        }
        let scale = max(1, CGFloat(rep.pixelsWide) / max(1, image.size.width))
        PinWindow.show(image: cg, scale: scale, fileURL: nil)
    }

    // Main menu actions when no other window handles them
    @objc func openSettings(_ sender: Any?) { SettingsWindowController.show() }
    @objc func openImage(_ sender: Any?) { EditorWindowController.openWithPanel() }
}

/// A menu item backed by a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, symbol: String?, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            // AppKit hides menu item images by default on macOS 27.
            if #available(macOS 27.0, *) { preferredImageVisibility = .visible }
        }
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func run() {
        // Wait for the menu to close before freezing the screen.
        MainLoop.run(after: 0.12) { self.handler() }
    }
}

enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()

        let app = submenu(main, String(localized: "Printou"))
        app.addItem(withTitle: String(localized: "About Printou"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Settings…"), action: #selector(AppDelegate.openSettings(_:)), keyEquivalent: ",")
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Hide Printou"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: String(localized: "Quit Printou"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = submenu(main, String(localized: "File"))
        file.addItem(withTitle: String(localized: "Open Image…"), action: #selector(AppDelegate.openImage(_:)), keyEquivalent: "o")
        file.addItem(.separator())
        file.addItem(withTitle: String(localized: "Save"), action: #selector(EditorWindowController.saveDocument(_:)), keyEquivalent: "s")
        let saveAs = file.addItem(withTitle: String(localized: "Save As…"), action: #selector(EditorWindowController.saveDocumentAs(_:)), keyEquivalent: "s")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(.separator())
        file.addItem(withTitle: String(localized: "Add Image from File…"), action: #selector(EditorWindowController.addImageFromFile(_:)), keyEquivalent: "i")
        let addShot = file.addItem(withTitle: String(localized: "Add New Capture"), action: #selector(EditorWindowController.addNewScreenshot(_:)), keyEquivalent: "i")
        addShot.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(.separator())
        file.addItem(withTitle: String(localized: "Print…"), action: #selector(EditorWindowController.printImage(_:)), keyEquivalent: "p")
        file.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let edit = submenu(main, String(localized: "Edit"))
        edit.addItem(withTitle: String(localized: "Undo"), action: #selector(CanvasView.undo(_:)), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: String(localized: "Redo"), action: #selector(CanvasView.redo(_:)), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "Delete"), action: #selector(NSText.delete(_:)), keyEquivalent: "")
        edit.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: String(localized: "Duplicate Object"), action: #selector(CanvasView.duplicate(_:)), keyEquivalent: "d")

        let window = submenu(main, String(localized: "Window"))
        window.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.windowsMenu = window

        return main
    }

    private static func submenu(_ parent: NSMenu, _ title: String) -> NSMenu {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        item.submenu = menu
        parent.addItem(item)
        return menu
    }
}
