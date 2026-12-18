import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    private static var openControllers: [EditorWindowController] = []

    let doc: EditorDocument
    let item: CaptureItem
    private let canvas: CanvasView
    /// Save preserves editable projects opened from .printou files.
    var projectURL: URL?

    static func open(item: CaptureItem) {
        guard let image = item.image else { return }
        let controller = EditorWindowController(doc: EditorDocument(image: image, pixelScale: item.scale), item: item)
        openControllers.append(controller)
        AppPresence.windowOpened()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    static func open(fileURL: URL) {
        if fileURL.pathExtension.lowercased() == "printou" {
            do {
                let project = try PrintouProject.read(from: fileURL)
                guard let doc = project.makeDocument() else { throw CaptureError.cropFailed }
                let item = CaptureItem(kind: .image, image: doc.base, fileURL: fileURL, scale: doc.pixelScale, isInUserFolder: true)
                let controller = EditorWindowController(doc: doc, item: item)
                controller.projectURL = fileURL
                openControllers.append(controller)
                AppPresence.windowOpened()
                controller.showWindow(nil)
                controller.window?.makeKeyAndOrderFront(nil)
                History.add(fileURL)
            } catch {
                HUD.error(String(format: String(localized: "Couldn’t open the project: %@"), error.localizedDescription))
            }
            return
        }
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            HUD.error(String(format: String(localized: "Couldn’t open %@"), fileURL.lastPathComponent))
            return
        }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let dpi = props?[kCGImagePropertyDPIWidth] as? Double ?? 72
        let scale = max(1, CGFloat(dpi / 72).rounded())
        open(item: CaptureItem(kind: .image, image: image, fileURL: fileURL, scale: scale, isInUserFolder: true))
    }

    static func openWithPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .printouProject]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url { open(fileURL: url) }
    }

    private init(doc: EditorDocument, item: CaptureItem) {
        self.doc = doc
        self.item = item
        canvas = CanvasView(doc: doc)

        let visible = NSScreen.withMouse().visibleFrame
        let pts = CGSize(width: CGFloat(doc.base.width) / doc.pixelScale, height: CGFloat(doc.base.height) / doc.pixelScale)
        let size = CGSize(width: min(max(pts.width, 1020), visible.width * 0.92),
                          height: min(max(pts.height + 108, 520), visible.height * 0.92))
        let window = NSWindow(contentRect: CGRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                                                  width: size.width, height: size.height),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = item.fileURL.lastPathComponent
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = CGSize(width: 1020, height: 480)
        window.backgroundColor = NSColor(calibratedWhite: 0.1, alpha: 1)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self

        let actions = EditorActions(
            copy: { [weak self] in self?.copyImage() },
            save: { [weak self] in self?.saveDocument(nil) },
            saveAs: { [weak self] in self?.saveDocumentAs(nil) },
            pin: { [weak self] in self?.pinImage() },
            done: { [weak self] in self?.done() },
            exportFile: { [weak self] in self?.exportTempFile() },
            fit: { [weak self] in self?.doc.zoom = nil; self?.canvas.resetPan() }
        )
        let topBar = NSHostingView(rootView: EditorTopBar(doc: doc, actions: actions))
        let bottomBar = NSHostingView(rootView: EditorBottomBar(doc: doc, actions: actions))
        topBar.sizingOptions = [.intrinsicContentSize]
        bottomBar.sizingOptions = [.intrinsicContentSize]
        topBar.safeAreaRegions = [] // align with window controls
        bottomBar.safeAreaRegions = []
        let container = NSView()
        for v in [canvas, topBar, bottomBar] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(v)
        }
        NSLayoutConstraint.activate([
            canvas.topAnchor.constraint(equalTo: container.topAnchor),
            canvas.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            // Align with the window controls.
            topBar.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            topBar.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 76),
            topBar.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            bottomBar.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),
            bottomBar.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            bottomBar.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
        ])
        if Settings.shared.editorAlwaysOnTop { window.level = .floating }
        window.contentView = container
        canvas.onCopy = { [weak self] in self?.copyImage() }
        window.makeFirstResponder(canvas)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Actions

    private func rendered() -> CGImage? {
        window?.makeFirstResponder(canvas) // commit pending text
        guard let image = doc.render() else {
            HUD.error(String(localized: "Couldn’t render the image."))
            return nil
        }
        return image
    }

    func copyImage() {
        guard let image = rendered() else { return }
        Output.copyToPasteboard(image, scale: doc.pixelScale)
        HUD.show(String(localized: "Copied"))
    }

    @discardableResult
    private func save(image: CGImage) -> Bool {
        if let projectURL {
            do {
                guard let project = PrintouProject(doc: doc) else { throw CaptureError.cropFailed }
                try project.write(to: projectURL)
                item.image = image
                doc.markSaved()
                return true
            } catch {
                HUD.error(String(format: String(localized: "Couldn’t save the project: %@"), error.localizedDescription))
                return false
            }
        }
        do {
            if item.isInUserFolder {
                try Output.write(image, scale: doc.pixelScale, to: item.fileURL)
            } else {
                item.fileURL = try Output.write(image, scale: doc.pixelScale, toUserFolder: true)
                item.isInUserFolder = true
            }
            item.image = image
            History.add(item.fileURL)
            doc.markSaved()
            window?.title = item.fileURL.lastPathComponent
            return true
        } catch {
            HUD.error(String(format: String(localized: "Couldn’t save: %@"), error.localizedDescription))
            return false
        }
    }

    @objc func saveDocument(_ sender: Any?) {
        guard let image = rendered(), save(image: image) else { return }
        HUD.show(String(format: String(localized: "Saved to %@"), item.fileURL.deletingLastPathComponent().lastPathComponent))
    }

    @objc func saveDocumentAs(_ sender: Any?) {
        guard let image = rendered(), let window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .printouProject]
        panel.allowsOtherFileTypes = false
        panel.nameFieldStringValue = item.fileURL.deletingPathExtension().lastPathComponent
        panel.directoryURL = Settings.shared.saveFolder
        panel.message = String(localized: "Choose “Printou Project” as the format to keep your annotations editable.")
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            if url.pathExtension.lowercased() == "printou" {
                do {
                    guard let project = PrintouProject(doc: self.doc) else { throw CaptureError.cropFailed }
                    try project.write(to: url)
                    self.projectURL = url
                    self.doc.markSaved()
                    History.add(url)
                    HUD.show(String(localized: "Project saved. You can edit it later."))
                } catch {
                    HUD.error(error.localizedDescription)
                }
                return
            }
            do {
                try Output.write(image, scale: self.doc.pixelScale, to: url)
                self.item.fileURL = url
                self.item.isInUserFolder = true
                self.item.image = image
                self.doc.markSaved()
                History.add(url)
                window.title = url.lastPathComponent
            } catch {
                HUD.error(error.localizedDescription)
            }
        }
    }

    /// Create a temporary file of the edited image for dragging or sharing.
    func exportTempFile() -> URL? {
        guard let image = rendered() else { return nil }
        let name = item.fileURL.deletingPathExtension().lastPathComponent
        let url = Output.uniqueURL(in: Output.tempFolder, name: name, ext: "png")
        do {
            try Output.write(image, scale: doc.pixelScale, to: url)
            return url
        } catch {
            HUD.error(error.localizedDescription)
            return nil
        }
    }

    @objc func printImage(_ sender: Any?) {
        guard let image = rendered() else { return }
        let view = NSImageView(image: image.nsImage(scale: doc.pixelScale))
        view.frame = CGRect(origin: .zero, size: view.image?.size ?? .zero)
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        NSPrintOperation(view: view, printInfo: info).runModal(for: window!, delegate: nil, didRun: nil, contextInfo: nil)
    }

    /// ⌘I adds an image file beside the current image.
    @objc func addImageFromFile(_ sender: Any?) {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.beginSheetModal(for: window) { [weak self] r in
            guard r == .OK, let url = panel.url, let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return }
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
            let scale = max(1, CGFloat((props?[kCGImagePropertyDPIWidth] as? Double ?? 72) / 72).rounded())
            self?.doc.insertImage(img, scale: scale)
        }
    }

    /// ⇧⌘I adds a fresh screenshot to this canvas.
    @objc func addNewScreenshot(_ sender: Any?) {
        window?.orderOut(nil)
        CaptureCoordinator.shared.captureArea(imageHandler: { [weak self] image, scale in
            guard let self else { return }
            self.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            if let image { self.doc.insertImage(image, scale: scale) }
        })
    }

    func pinImage() {
        guard let image = rendered() else { return }
        PinWindow.show(image: image, scale: doc.pixelScale, fileURL: nil)
    }

    /// Save, copy and close.
    func done() {
        guard let image = rendered(), save(image: image) else { return }
        Output.copyToPasteboard(image, scale: doc.pixelScale)
        HUD.show(String(localized: "Saved and copied"))
        window?.close()
        if Settings.shared.showQuickAccess { QuickAccess.shared.show(item) }
    }

    // MARK: Window

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.makeFirstResponder(canvas) // commit pending text before checking for changes
        let dirty = doc.isDirty
        EditorLog.close(window: sender, asked: dirty)
        guard dirty else { return true }
        askToSave(on: sender)
        return false
    }

    /// Attach the prompt to this window so it stays visible and only blocks this editor.
    private func askToSave(on window: NSWindow) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Save changes?")
        alert.informativeText = String(localized: "Your annotations will be lost if you close without saving.")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}" // AppKit automatically assigns Esc only to “Cancel”
        alert.addButton(withTitle: String(localized: "Discard"))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn:
                guard let image = self.rendered(), self.save(image: image) else { return }
                window.close()
            case .alertThirdButtonReturn:
                window.close()
            default:
                break
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        Self.openControllers.removeAll { $0 === self }
        AppPresence.windowClosed()
    }
}

struct EditorActions {
    let copy: () -> Void
    let save: () -> Void
    let saveAs: () -> Void
    let pin: () -> Void
    let done: () -> Void
    let exportFile: () -> URL?
    let fit: () -> Void
}

/// Glass toolbar aligned with the title bar.
struct EditorTopBar: View {
    @ObservedObject var doc: EditorDocument
    let actions: EditorActions
    @State private var showStyle = false
    @State private var showBackground = false
    @State private var showResize = false
    @ObservedObject private var settings = Settings.shared
    @Namespace private var glass

    static let palette: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple, .systemPink, .black, .white]
    private let mainTools: [AnnotationTool] = AnnotationTool.allCases.filter { $0 != .crop && $0 != .image }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                // Crop and background
                HStack(spacing: 2) {
                    toolButton(.crop)
                    Button { showResize.toggle() } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 30, height: 30)
                            .foregroundStyle(doc.outputSize != nil ? Color.white : Color.primary)
                            .background { if doc.outputSize != nil { Circle().fill(Color.accentColor) } }
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Resize"))
                    .popover(isPresented: $showResize, arrowEdge: .bottom) { ResizePopover(doc: doc) }
                    Button { showBackground.toggle() } label: {
                        Image(systemName: "square.on.square.dashed")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 30, height: 30)
                            .foregroundStyle(doc.background != nil ? Color.white : Color.primary)
                            .background { if doc.background != nil { Circle().fill(Color.accentColor) } }
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Background (B)"))
                    .popover(isPresented: $showBackground, arrowEdge: .bottom) { BackgroundPopover(doc: doc) }
                }
                .padding(3)
                .glassEffect(.regular, in: .capsule)

                Spacer(minLength: 0)

                // Tools
                HStack(spacing: 1) {
                    ForEach(mainTools) { toolButton($0) }
                    Divider().frame(height: 18).padding(.horizontal, 3)
                    Button { showStyle.toggle() } label: {
                        Circle().fill(Color(cgColor: doc.color)).frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                            .frame(width: 30, height: 30)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Color and thickness (= and - change size)"))
                    .popover(isPresented: $showStyle, arrowEdge: .bottom) { stylePopover }
                    Button(action: doc.undo) { Image(systemName: "arrow.uturn.backward").frame(width: 28, height: 30) }
                        .buttonStyle(.plain).disabled(!doc.canUndo).help(String(localized: "Undo (⌘Z)"))
                    Button(action: doc.redo) { Image(systemName: "arrow.uturn.forward").frame(width: 28, height: 30) }
                        .buttonStyle(.plain).disabled(!doc.canRedo).help(String(localized: "Redo (⇧⌘Z)"))
                }
                .padding(3)
                .glassEffect(.regular, in: .capsule)

                Spacer(minLength: 0)

                Button(String(localized: "Save As…"), action: actions.saveAs).glassButton()
                Button(String(localized: "Done"), action: actions.done).glassButton(prominent: true).help(String(localized: "Save, Copy and Close"))
            }
        }
        .padding(.vertical, 6)
    }

    private func toolButton(_ tool: AnnotationTool) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { doc.tool = tool } } label: {
            Image(systemName: tool.symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 30)
                .foregroundStyle(doc.tool == tool ? Color.white : Color.primary)
                .background {
                    if doc.tool == tool {
                        Circle().fill(Color.accentColor).matchedGeometryEffect(id: "selected", in: glass)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(tool.title)
    }

    private var stylePopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Self.palette, id: \.self) { c in
                    let selected = sameColor(c.cgColor, doc.color)
                    Circle().fill(Color(nsColor: c)).frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(selected ? Color.accentColor : .white.opacity(0.3), lineWidth: selected ? 3 : 1))
                        .onTapGesture { doc.color = c.cgColor }
                }
                ColorPicker("", selection: $doc.color, supportsOpacity: false).labelsHidden()
            }
            HStack(spacing: 8) {
                Text(String(localized: "My Colors")).font(.system(size: 12)).foregroundStyle(.secondary)
                ForEach(settings.myColors, id: \.self) { hex in
                    if let c = NSColor(hex: hex) {
                        Circle().fill(Color(nsColor: c)).frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1))
                            .onTapGesture { doc.color = c.cgColor }
                            .contextMenu { Button(String(localized: "Remove")) { settings.myColors.removeAll { $0 == hex } } }
                    }
                }
                Button {
                    let hex = (NSColor(cgColor: doc.color) ?? .red).hexString
                    if !settings.myColors.contains(hex) { settings.myColors.append(hex) }
                } label: { Image(systemName: "plus.circle") }
                .buttonStyle(.plain)
                .help(String(localized: "Save Current Color"))
            }
            HStack {
                Text(String(localized: "Thickness")).font(.system(size: 12))
                Slider(value: $doc.lineWidth, in: 1...16, step: 1)
                Text("\(Int(doc.lineWidth))").font(.system(size: 12).monospacedDigit()).frame(width: 22)
            }
            if doc.tool == .counter {
                Stepper(String(format: String(localized: "Start counting at %@"), String(doc.counterStart)), value: $doc.counterStart, in: 0...999)
                    .font(.system(size: 12))
            }
        }
        .padding(14)
        .frame(width: 360)
    }

    private func sameColor(_ a: CGColor, _ b: CGColor) -> Bool {
        guard let x = NSColor(cgColor: a)?.usingColorSpace(.sRGB), let y = NSColor(cgColor: b)?.usingColorSpace(.sRGB) else { return false }
        return abs(x.redComponent - y.redComponent) < 0.01 && abs(x.greenComponent - y.greenComponent) < 0.01
            && abs(x.blueComponent - y.blueComponent) < 0.01
    }
}

/// Background tool options.
private struct BackgroundPopover: View {
    @ObservedObject var doc: EditorDocument

    private var enabled: Binding<Bool> {
        Binding(get: { doc.background != nil }, set: { doc.background = $0 ? EditorBackground() : nil })
    }

    private func bind<T>(_ key: WritableKeyPath<EditorBackground, T>) -> Binding<T> {
        Binding(get: { (doc.background ?? EditorBackground())[keyPath: key] },
                set: { var b = doc.background ?? EditorBackground(); b[keyPath: key] = $0; doc.background = b })
    }

    var body: some View {
        Form {
            Toggle(String(localized: "Background"), isOn: enabled)
            Group {
                Picker(String(localized: "Style"), selection: bind(\.style)) {
                    ForEach(WindowBackground.allCases.filter { $0 != .transparent }) { Text($0.title).tag($0) }
                }
                Slider(value: bind(\.padding), in: 8...160, step: 4) { Text(String(localized: "Padding")) }
                Slider(value: bind(\.cornerRadius), in: 0...40, step: 2) { Text(String(localized: "Corners")) }
                Toggle(String(localized: "Shadow"), isOn: bind(\.shadow))
            }
            .disabled(doc.background == nil)
            Section(String(localized: "Presets")) {
                ForEach(settings.backgroundPresets) { preset in
                    HStack {
                        Button(preset.name) { doc.background = EditorBackground(preset) }.buttonStyle(.plain)
                        Spacer()
                        if settings.autoBackgroundPreset == preset.name {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(Color.accentColor).help(String(localized: "Applied to all captures"))
                        }
                        Menu {
                            Button(settings.autoBackgroundPreset == preset.name ? String(localized: "Stop applying to all captures") : String(localized: "Apply to all captures")) {
                                settings.autoBackgroundPreset = settings.autoBackgroundPreset == preset.name ? "" : preset.name
                            }
                            if let bg = doc.background {
                                Button(String(localized: "Update with current background")) {
                                    if let i = settings.backgroundPresets.firstIndex(of: preset) {
                                        settings.backgroundPresets[i] = bg.preset(named: preset.name)
                                    }
                                }
                            }
                            Divider()
                            Button(String(localized: "Delete"), role: .destructive) {
                                settings.backgroundPresets.removeAll { $0 == preset }
                                if settings.autoBackgroundPreset == preset.name { settings.autoBackgroundPreset = "" }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.button).buttonStyle(.plain).fixedSize()
                    }
                }
                Button(String(localized: "Save current background as preset…"), action: savePreset).disabled(doc.background == nil)
            }
        }
        .formStyle(.grouped)
        .frame(width: 360)
    }

    @ObservedObject private var settings = Settings.shared

    private func savePreset() {
        guard let bg = doc.background else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Preset Name")
        let field = NSTextField(string: String(format: String(localized: "My Background %@"), String(settings.backgroundPresets.count + 1)))
        field.frame = CGRect(x: 0, y: 0, width: 240, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        settings.backgroundPresets.removeAll { $0.name == name }
        settings.backgroundPresets.append(bg.preset(named: name))
    }
}

/// Resize the exported image in pixels or percent, optionally preserving the aspect ratio.
private struct ResizePopover: View {
    @ObservedObject var doc: EditorDocument
    @State private var percent = false
    @State private var keepRatio = true
    @State private var width: Double = 0
    @State private var height: Double = 0

    private var natural: CGSize { doc.naturalSize }

    var body: some View {
        Form {
            Picker(String(localized: "Unit"), selection: $percent) {
                Text(String(localized: "Pixels")).tag(false)
                Text(String(localized: "Percentage")).tag(true)
            }
            .pickerStyle(.segmented)
            TextField(String(localized: "Width"), value: $width, format: .number.precision(.fractionLength(0)))
                .onChange(of: width) { _, w in
                    guard keepRatio else { return }
                    let h = percent ? w : (w * natural.height / max(1, natural.width)).rounded()
                    if abs(h - height) > 0.5 { height = h }
                }
            TextField(String(localized: "Height"), value: $height, format: .number.precision(.fractionLength(0)))
                .onChange(of: height) { _, h in
                    guard keepRatio else { return }
                    let w = percent ? h : (h * natural.width / max(1, natural.height)).rounded()
                    if abs(w - width) > 0.5 { width = w }
                }
            Toggle(String(localized: "Keep aspect ratio"), isOn: $keepRatio)
            Text(String(format: String(localized: "Original: %@ × %@ px"), String(Int(natural.width)), String(Int(natural.height)))).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(String(localized: "Original Size")) { doc.outputSize = nil; load() }
                Spacer()
                Button(String(localized: "Apply")) {
                    let size = percent
                        ? CGSize(width: natural.width * width / 100, height: natural.height * height / 100)
                        : CGSize(width: width, height: height)
                    doc.resizeOutput(to: size)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 320)
        .onAppear(perform: load)
        .onChange(of: percent) { _, _ in load() }
    }

    private func load() {
        let current = doc.outputSize ?? natural
        if percent {
            width = (current.width / max(1, natural.width) * 100).rounded()
            height = (current.height / max(1, natural.height) * 100).rounded()
        } else {
            width = current.width
            height = current.height
        }
    }
}

/// Bottom bar with zoom, drag handle and actions.
struct EditorBottomBar: View {
    @ObservedObject var doc: EditorDocument
    let actions: EditorActions

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    Button(String(localized: "Fit to Window"), action: actions.fit)
                    Divider()
                    ForEach([0.5, 1, 2, 4], id: \.self) { z in
                        Button("\(Int(z * 100))%") { doc.zoom = z }
                    }
                } label: {
                    Text(doc.zoom.map { "\(Int(($0 * 100).rounded()))%" } ?? String(localized: "Fit"))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .frame(width: 64)
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .fixedSize()

                if doc.isCropped {
                    Button(String(localized: "Undo Crop"), systemImage: "crop", action: doc.resetCrop).glassButton()
                }
                if let size = doc.outputSize {
                    Text(String(format: String(localized: "Output: %@ × %@ px"), String(Int(size.width)), String(Int(size.height))))
                        .font(.system(size: 11).monospacedDigit())
                        .padding(.horizontal, 10).frame(height: 28)
                        .glassEffect(.regular, in: .capsule)
                }

                Spacer(minLength: 0)

                FileDragHandle(provider: actions.exportFile)
                    .frame(width: 150, height: 32)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .help(String(localized: "Drag to another app"))

                Spacer(minLength: 0)

                HStack(spacing: 2) {
                    ShareButton(provider: actions.exportFile).frame(width: 32, height: 30).help(String(localized: "Share"))
                    iconButton("pin", String(localized: "Pin to Screen"), actions.pin)
                    iconButton("doc.on.doc", String(localized: "Copy (⌘C)"), actions.copy)
                    iconButton("square.and.arrow.down", String(localized: "Save (⌘S)"), actions.save)
                }
                .padding(3)
                .glassEffect(.regular, in: .capsule)
            }
        }
        .padding(.vertical, 6)
    }

    private func iconButton(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(width: 32, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Drag the edited image as a file.
private struct FileDragHandle: NSViewRepresentable {
    let provider: () -> URL?

    func makeNSView(context: Context) -> HandleView { HandleView(provider: provider) }
    func updateNSView(_ view: HandleView, context: Context) { view.provider = provider }

    final class HandleView: NSView, NSDraggingSource {
        var provider: () -> URL?
        private let label = NSTextField(labelWithString: String(localized: "≡  Drag Me  ≡"))

        init(provider: @escaping () -> URL?) {
            self.provider = provider
            super.init(frame: .zero)
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
            label.centerXAnchor.constraint(equalTo: centerXAnchor).isActive = true
            label.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }

        required init?(coder: NSCoder) { fatalError() }
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

        override func mouseDragged(with event: NSEvent) {
            guard let url = provider() else { return }
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            item.setDraggingFrame(bounds, contents: NSImage(contentsOf: url) ?? NSImage())
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy] : []
        }
    }
}

/// Open the macOS sharing menu.
private struct ShareButton: NSViewRepresentable {
    let provider: () -> URL?

    func makeNSView(context: Context) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: String(localized: "Share"))!,
                         target: context.coordinator, action: #selector(Coordinator.share(_:)))
        b.isBordered = false
        return b
    }

    func updateNSView(_ view: NSButton, context: Context) { context.coordinator.provider = provider }
    func makeCoordinator() -> Coordinator { Coordinator(provider: provider) }

    final class Coordinator: NSObject {
        var provider: () -> URL?
        init(provider: @escaping () -> URL?) { self.provider = provider }
        @objc func share(_ sender: NSButton) {
            guard let url = provider() else { return }
            NSSharingServicePicker(items: [url]).show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }
}
