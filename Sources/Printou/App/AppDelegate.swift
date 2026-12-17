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

        registerHotkeys()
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

        // Atalhos de linha de comando: --open <arquivo>, --quick-access <arquivo>, --settings, --welcome
        let args = CommandLine.arguments
        for (flag, quick) in [("--open", false), ("--quick-access", true)] {
            if let i = args.firstIndex(of: flag), i + 1 < args.count {
                Self.openFile(URL(fileURLWithPath: args[i + 1]), showQuickAccess: quick)
            }
        }
        if args.contains("--settings") { SettingsWindowController.show() }
        if args.contains("--demo-all-in-one") {
            // Demonstração com imagem sintética (não usa a tela real).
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

        // Primeira abertura: a tela de boas-vindas pede a permissão no passo 1. Nas seguintes, pede aqui, uma vez só.
        if args.contains("--welcome") || Welcome.shouldShow() {
            WelcomeWindowController.show()
        } else if !UserDefaults.standard.bool(forKey: "askedScreenCapture"), !Permissions.hasScreenCapture {
            UserDefaults.standard.set(true, forKey: "askedScreenCapture")
            CGRequestScreenCaptureAccess()
        }
    }

    /// "Abrir com > Printou" ou arrastar arquivos para o ícone: imagem abre no editor, vídeo no editor de vídeo.
    func application(_ sender: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.scheme == "printou" {
                handleURLScheme(url)
            } else {
                Self.openFile(url, showQuickAccess: false)
            }
        }
    }

    /// printou://captureArea, printou://recordScreen… (nomes das ações em Atalhos).
    private func handleURLScheme(_ url: URL) {
        guard Settings.shared.urlSchemeAPI else {
            HUD.error("A API por URL está desligada (Ajustes › Avançado)")
            return
        }
        let name = url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let action = HotkeyAction.allCases.first(where: { $0.rawValue.lowercased() == name.lowercased() }) {
            CaptureCoordinator.shared.perform(action)
        } else if name.lowercased() == "settings" {
            SettingsWindowController.show()
        } else {
            HUD.error("Ação desconhecida: \(name)")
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

    // MARK: Atalhos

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
            HUD.error("Atalho já usado por outro app: \(failed.joined(separator: ", "))")
        }
    }

    // MARK: Barra de menus

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let recorder = RecordingController.shared
        if recorder.isRecording {
            let image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "Parar gravação")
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
        icons.title = "Ocultar ícones da mesa"
        menu.addItem(icons)
        menu.addItem(.separator())
        let open = Self.action(.annotateOpenFile, symbol: "pencil.and.outline")
        open.title = "Abrir…"
        menu.addItem(open)
        let clip = Self.action(.annotateClipboard, symbol: "doc.on.clipboard")
        clip.title = "Abrir da área de transferência"
        menu.addItem(clip)
        let pin = Self.action(.pinChooseImage, symbol: "pin")
        pin.title = "Fixar na tela…"
        menu.addItem(pin)
        menu.addItem(.separator())

        let history = Self.action(.openCaptureHistory, symbol: "clock.arrow.circlepath")
        history.title = "Histórico de capturas…"
        menu.addItem(history)
        if PinWindow.hasLocked {
            menu.addItem(ClosureMenuItem(title: "Destravar imagens fixadas", symbol: "lock.open") { PinWindow.unlockAll() })
        }
        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem(title: "Boas-vindas…", symbol: nil) { WelcomeWindowController.show() })
        menu.addItem(ClosureMenuItem(title: "Sobre o Printou…", symbol: nil) {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.orderFrontStandardAboutPanel(nil)
        })
        let settings = ClosureMenuItem(title: "Ajustes…", symbol: nil) { SettingsWindowController.show() }
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Sair", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    static func action(_ a: HotkeyAction, symbol: String) -> NSMenuItem {
        var title = a.title
        if a == .recordScreen { title = RecordingController.shared.isRecording ? "Parar gravação" : "Gravar tela" }
        if a == .captureText { title = "Capturar texto (OCR)" }
        let item = ClosureMenuItem(title: title, symbol: symbol) {
            CaptureCoordinator.shared.perform(a) // o item já espera o menu sair da tela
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
            HUD.error("Não há imagem na área de transferência")
            return
        }
        let scale = max(1, CGFloat(rep.pixelsWide) / max(1, image.size.width))
        PinWindow.show(image: cg, scale: scale, fileURL: nil)
    }

    // Ações do menu principal (quando não há outra janela tratando)
    @objc func openSettings(_ sender: Any?) { SettingsWindowController.show() }
    @objc func openImage(_ sender: Any?) { EditorWindowController.openWithPanel() }
}

/// NSMenuItem com closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, symbol: String?, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            // No macOS 27 o AppKit esconde as imagens dos itens por padrão.
            if #available(macOS 27.0, *) { preferredImageVisibility = .visible }
        }
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func run() {
        // Deixa o menu fechar antes de congelar a tela.
        MainLoop.run(after: 0.12) { self.handler() }
    }
}

enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()

        let app = submenu(main, "Printou")
        app.addItem(withTitle: "Sobre o Printou", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Ajustes…", action: #selector(AppDelegate.openSettings(_:)), keyEquivalent: ",")
        app.addItem(.separator())
        app.addItem(withTitle: "Ocultar o Printou", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Sair do Printou", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = submenu(main, "Arquivo")
        file.addItem(withTitle: "Abrir imagem…", action: #selector(AppDelegate.openImage(_:)), keyEquivalent: "o")
        file.addItem(.separator())
        file.addItem(withTitle: "Salvar", action: #selector(EditorWindowController.saveDocument(_:)), keyEquivalent: "s")
        let saveAs = file.addItem(withTitle: "Salvar como…", action: #selector(EditorWindowController.saveDocumentAs(_:)), keyEquivalent: "s")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(.separator())
        file.addItem(withTitle: "Adicionar imagem de arquivo…", action: #selector(EditorWindowController.addImageFromFile(_:)), keyEquivalent: "i")
        let addShot = file.addItem(withTitle: "Adicionar nova captura", action: #selector(EditorWindowController.addNewScreenshot(_:)), keyEquivalent: "i")
        addShot.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(.separator())
        file.addItem(withTitle: "Imprimir…", action: #selector(EditorWindowController.printImage(_:)), keyEquivalent: "p")
        file.addItem(withTitle: "Fechar", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let edit = submenu(main, "Editar")
        edit.addItem(withTitle: "Desfazer", action: #selector(CanvasView.undo(_:)), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Refazer", action: #selector(CanvasView.redo(_:)), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Recortar", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Colar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Apagar", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        edit.addItem(withTitle: "Selecionar tudo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Duplicar objeto", action: #selector(CanvasView.duplicate(_:)), keyEquivalent: "d")

        let window = submenu(main, "Janela")
        window.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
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
