import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private static var shared: SettingsWindowController?

    static func show() {
        if shared == nil { shared = SettingsWindowController() }
        guard let shared, let window = shared.window else { return }
        if !window.isVisible {
            AppPresence.windowOpened()
            window.center()
        }
        shared.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private init() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 860, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = String(localized: "Printou Settings")
        window.toolbarStyle = .unified
        window.minSize = CGSize(width: 760, height: 520)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(settings: .shared))
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) { AppPresence.windowClosed() }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, shortcuts, quickAccess, wallpaper, screenshots, recording, annotate, advanced, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .shortcuts: String(localized: "Shortcuts")
        case .quickAccess: String(localized: "Quick Access")
        case .wallpaper: String(localized: "Wallpaper")
        case .screenshots: String(localized: "Screenshots")
        case .recording: String(localized: "Screen Recording")
        case .annotate: String(localized: "Annotate")
        case .advanced: String(localized: "Advanced")
        case .about: String(localized: "About")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .shortcuts: "command"
        case .quickAccess: "rectangle.stack.fill"
        case .wallpaper: "photo.fill"
        case .screenshots: "camera.fill"
        case .recording: "video.fill"
        case .annotate: "pencil.tip"
        case .advanced: "wrench.and.screwdriver.fill"
        case .about: "info.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .shortcuts: .gray
        case .quickAccess: .green
        case .wallpaper: .teal
        case .screenshots: .blue
        case .recording: .red
        case .annotate: .orange
        case .advanced: .purple
        case .about: .gray
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @State private var pane: SettingsPane? = .general

    var body: some View {
        NavigationSplitView {
            List(selection: $pane) {
                ForEach(SettingsPane.allCases.filter { $0 != .about }) { p in
                    paneLabel(p).tag(p)
                }
                Section {
                    paneLabel(.about).tag(SettingsPane.about)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            Group {
                switch pane ?? .general {
                case .general: GeneralPane(settings: settings)
                case .shortcuts: ShortcutsPane(settings: settings)
                case .quickAccess: QuickAccessPane(settings: settings)
                case .wallpaper: WallpaperPane(settings: settings)
                case .screenshots: ScreenshotsPane(settings: settings)
                case .recording: RecordingPane(settings: settings)
                case .annotate: AnnotatePane(settings: settings)
                case .advanced: AdvancedPane(settings: settings)
                case .about: AboutPane()
                }
            }
            .formStyle(.grouped)
            .navigationTitle((pane ?? .general).title)
        }
    }

    private func paneLabel(_ p: SettingsPane) -> some View {
        Label {
            Text(p.title)
        } icon: {
            Image(systemName: p.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(p.color.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

// MARK: - Components

private struct OptionPicker<T: SettingOption>: View {
    let title: String
    @Binding var selection: T
    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(T.allCases) { Text($0.title).tag($0) }
        }
    }
}

private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary) }
}

// MARK: - General

private struct GeneralPane: View {
    @ObservedObject var settings: Settings
    @State private var relaunching = false

    private func relaunch() {
        guard !RecordingController.shared.isRecording,
              !NSApp.windows.contains(where: { window in
                  guard window.isVisible else { return false }
                  return (window.windowController as? EditorWindowController)?.doc.isDirty == true
                      || window.windowController is VideoEditorWindowController
              }) else {
            HUD.error(String(localized: "Finish recording and close open edits before relaunching."))
            return
        }
        relaunching = true
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--relaunch-from", String(ProcessInfo.processInfo.processIdentifier)]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { app, _ in
            DispatchQueue.main.async {
                if app != nil {
                    NSApp.terminate(nil)
                } else {
                    relaunching = false
                    HUD.error(String(localized: "Couldn’t reopen Printou."))
                }
            }
        }
    }

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section(String(localized: "App")) {
                Picker(String(localized: "Language"), selection: $settings.language) {
                    Text(String(localized: "System")).tag(AppLanguage.system)
                    Text(verbatim: "English").tag(AppLanguage.english)
                    Text(verbatim: "Portugu\u{ea}s").tag(AppLanguage.portuguese)
                }
                if settings.language.requiresRelaunch {
                    HStack {
                        Text(String(localized: "Relaunch Printou to use the new language."))
                        Spacer()
                        Button(String(localized: "Relaunch Now")) { relaunch() }
                            .disabled(relaunching)
                    }
                }
                Toggle(String(localized: "Launch at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                            HUD.error(String(format: String(localized: "Couldn’t change setting: %@"), error.localizedDescription))
                        }
                    }
                Toggle(String(localized: "Show icon in the menu bar"), isOn: $settings.showMenuBarIcon)
                if !settings.showMenuBarIcon {
                    Note(String(localized: "To open Settings without the icon, reopen Printou from Spotlight or Applications."))
                }
            }
            Section(String(localized: "Screenshot")) {
                Toggle(String(localized: "Hide desktop icons during capture"), isOn: $settings.hideDesktopIcons)
                Note(String(localized: "Printou uses your desktop wallpaper to cover the icons."))
            }
            Section(String(localized: "Sounds")) {
                Toggle(String(localized: "Play sounds"), isOn: $settings.playSound)
                HStack {
                    OptionPicker(title: String(localized: "Shutter sound"), selection: $settings.shutterSound)
                    Button { Sound.sound(settings.shutterSound)?.play() } label: { Image(systemName: "play.fill") }
                        .buttonStyle(.borderless)
                        .help(String(localized: "Listen"))
                }
                .disabled(!settings.playSound)
            }
            Section {
                HStack {
                    Text(String(localized: "Export location"))
                    Spacer()
                    Label(settings.saveFolder.lastPathComponent, systemImage: "folder.fill").foregroundStyle(.secondary)
                    Button(String(localized: "Choose…")) { chooseFolder() }
                }
            } header: {
                Text(String(localized: "Export"))
            } footer: {
                Note(String(localized: "The folder for files saved from Quick Access, after capture, or with other save actions."))
            }
            Section {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                    GridRow {
                        Text(String(localized: "Action")).foregroundStyle(.secondary)
                        Text(String(localized: "Screenshot")).foregroundStyle(.secondary).gridColumnAlignment(.center)
                        Text(String(localized: "Recording")).foregroundStyle(.secondary).gridColumnAlignment(.center)
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    row(String(localized: "Show Quick Access"), $settings.showQuickAccess, $settings.afterRecQuickAccess)
                    row(String(localized: "Copy to clipboard"), $settings.copyToClipboard, $settings.afterRecCopy)
                    row(String(localized: "Save"), $settings.saveToFile, $settings.afterRecSave)
                    row(String(localized: "Open the annotation editor"), $settings.afterShotAnnotate, nil)
                    row(String(localized: "Pin to Screen"), $settings.afterShotPin, nil)
                    row(String(localized: "Open the video editor"), nil, $settings.afterRecEditor)
                }
            } header: {
                Text(String(localized: "After Capture"))
            } footer: {
                Note(String(localized: "Choose what happens after taking a screenshot or recording."))
            }
        }
    }

    @ViewBuilder
    private func row(_ title: String, _ shot: Binding<Bool>?, _ rec: Binding<Bool>?) -> some View {
        GridRow {
            Text(title)
            cell(shot)
            cell(rec)
        }
    }

    @ViewBuilder
    private func cell(_ b: Binding<Bool>?) -> some View {
        if let b {
            Toggle("", isOn: b).labelsHidden().toggleStyle(.checkbox).gridColumnAlignment(.center)
        } else {
            Text("—").foregroundStyle(.tertiary).gridColumnAlignment(.center)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.saveFolder
        if panel.runModal() == .OK, let url = panel.url { settings.saveFolder = url }
    }
}

// MARK: - Shortcuts

private struct ShortcutsPane: View {
    @ObservedObject var settings: Settings
    @State private var search = ""

    private func matches(_ text: String) -> Bool {
        search.isEmpty || text.localizedCaseInsensitiveContains(search)
    }

    var body: some View {
        Form {
            if search.isEmpty {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "macOS shortcuts (⇧⌘3, ⇧⌘4, ⇧⌘5)"))
                            Text(SystemShortcuts.macOSShortcutsEnabled ? String(localized: "Currently assigned to macOS.") : String(localized: "Disabled in macOS and available to Printou."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(String(localized: "Use in Printou")) { SystemShortcuts.adopt() }
                        Button(String(localized: "Restore to macOS")) { SystemShortcuts.giveBack() }
                    }
                }
            }
            ForEach(HotkeyAction.sections, id: \.self) { section in
                let actions = HotkeyAction.allCases.filter { $0.section == section && matches($0.title) }
                if !actions.isEmpty {
                    Section(section) {
                        ForEach(actions) { action in
                            HStack {
                                Text(action.title)
                                Spacer()
                                ShortcutRecorder(hotkey: Binding(
                                    get: { settings.hotkeys[action] },
                                    set: { settings.hotkeys[action] = $0 }
                                ))
                            }
                        }
                    }
                }
            }
            let tools = AnnotationTool.allCases.filter { matches($0.name) }
            if !tools.isEmpty {
                Section {
                    ForEach(tools) { tool in
                        HStack {
                            Label(tool.name, systemImage: tool.symbol)
                            Spacer()
                            KeyCap(String(tool.shortcut).uppercased())
                        }
                    }
                    if matches(String(localized: "size")) {
                        HStack { Text(String(localized: "Increase tool size")); Spacer(); KeyCap("=") }
                        HStack { Text(String(localized: "Decrease tool size")); Spacer(); KeyCap("-") }
                    }
                } header: {
                    Text(String(localized: "Editor Tools"))
                } footer: {
                    Note(String(localized: "Single-key shortcuts available in the editor."))
                }
            }
            Section {
                Button(String(localized: "Restore Defaults")) { settings.resetHotkeys() }
            } footer: {
                Note(String(localized: "Click a shortcut and press the new combination. Press ⌫ to clear or Esc to cancel. To use ⌘⇧3/⌘⇧4, first disable macOS screenshot shortcuts in System Settings › Keyboard › Keyboard Shortcuts."))
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: String(localized: "Search shortcuts"))
    }
}

private struct KeyCap: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium).monospaced())
            .frame(minWidth: 130)
            .padding(.vertical, 4)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Record a keyboard shortcut.
struct ShortcutRecorder: View {
    @Binding var hotkey: Hotkey?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button { recording ? stop() : start() } label: {
            Text(recording ? String(localized: "Press shortcut…") : (hotkey?.display ?? String(localized: "Record shortcut")))
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(hotkey == nil && !recording ? .secondary : .primary)
                .frame(minWidth: 130)
        }
        .buttonStyle(.bordered)
        .tint(recording ? .accentColor : nil)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        HotKeyCenter.shared.unregisterAll() // prevent the current shortcut from firing while recording it
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let code = Int(event.keyCode)
            if code == kVK_Escape { stop(); return nil }
            if code == kVK_Delete || code == kVK_ForwardDelete { hotkey = nil; stop(); return nil }
            let mods = Hotkey.carbonModifiers(from: event.modifierFlags)
            let isFunctionKey = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12].contains(code)
            guard mods != 0 || isFunctionKey else { NSSound.beep(); return nil }
            hotkey = Hotkey(keyCode: UInt32(code), modifiers: mods)
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { recording = false }
        NotificationCenter.default.post(name: .hotkeysNeedRegistration, object: nil)
    }
}

extension Notification.Name {
    static let hotkeysNeedRegistration = Notification.Name("PrintouHotkeysNeedRegistration")
}

// MARK: - Quick Access

private struct QuickAccessPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section(String(localized: "Appearance")) {
                OptionPicker(title: String(localized: "Screen position"), selection: $settings.qaPosition)
                Toggle(isOn: $settings.qaFollowActiveScreen) {
                    Text(String(localized: "Follow the active display"))
                    Text(String(localized: "The active display is the one with the pointer."))
                }
                Slider(value: $settings.qaSize, in: 0.6...1.6, step: 0.2) { Text(String(localized: "Thumbnail size")) }
            }
            Section(String(localized: "Behavior")) {
                Toggle(String(localized: "Close automatically"), isOn: $settings.qaAutoClose)
                OptionPicker(title: String(localized: "Action"), selection: $settings.qaAutoCloseAction).disabled(!settings.qaAutoClose)
                Picker(String(localized: "Interval"), selection: $settings.qaAutoCloseInterval) {
                    ForEach([5.0, 10, 15, 30, 60], id: \.self) { Text(String(format: String(localized: "%@ seconds"), String(Int($0)))).tag($0) }
                }
                .disabled(!settings.qaAutoClose)
            }
            Section {
                Toggle(isOn: $settings.qaCloseAfterDrag) {
                    Text(String(localized: "Close after dragging"))
                    Text(String(localized: "Hold ⌥ (Option) to keep the thumbnail after dragging."))
                }
                Picker(selection: $settings.qaSaveAsks) {
                    Text(String(localized: "Save to export location")).tag(false)
                    Text(String(localized: "Ask where to save")).tag(true)
                } label: {
                    Text(String(localized: "Save Button"))
                    Text(String(localized: "Hold ⌥ (Option) to use the other option."))
                }
            }
        }
    }
}

// MARK: - Wallpaper

private struct WallpaperPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section {
                OptionPicker(title: String(localized: "Background"), selection: $settings.windowBackground)
                if settings.windowBackground == .custom {
                    HStack {
                        Text(settings.customWallpaperPath.isEmpty ? String(localized: "No image") : URL(fileURLWithPath: settings.customWallpaperPath).lastPathComponent)
                            .foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Button(String(localized: "Choose Image…")) {
                            let panel = NSOpenPanel()
                            panel.allowedContentTypes = [.image]
                            if panel.runModal() == .OK, let url = panel.url { settings.customWallpaperPath = url.path }
                        }
                    }
                }
                if settings.windowBackground != .transparent {
                    BackgroundPreview(style: settings.windowBackground)
                        .frame(height: 120)
                        .frame(maxWidth: .infinity)
                }
            } header: {
                Text(String(localized: "Window Capture Background"))
            } footer: {
                Note(String(localized: "Hold ⇧ (Shift) while capturing a window to get a transparent background. If you choose “Custom image” and enable hiding desktop icons in General, the same image covers those icons."))
            }
        }
    }
}

private struct BackgroundPreview: View {
    let style: WindowBackground
    var body: some View {
        let image: NSImage? = {
            guard let ctx = makeTopLeftContext(width: 480, height: 240) else { return nil }
            Backgrounds.fill(style, rect: CGRect(x: 0, y: 0, width: 480, height: 240), in: ctx, screen: nil)
            return ctx.makeImage().map { NSImage(cgImage: $0, size: CGSize(width: 240, height: 120)) }
        }()
        ZStack {
            if let image { Image(nsImage: image).resizable() }
            RoundedRectangle(cornerRadius: 6).fill(.background).frame(width: 140, height: 76).shadow(radius: 6)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 4) {
                        Circle().fill(.red).frame(width: 7)
                        Circle().fill(.yellow).frame(width: 7)
                        Circle().fill(.green).frame(width: 7)
                    }
                    .padding(6)
                }
        }
        .frame(width: 240, height: 120)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Screenshots

private struct ScreenshotsPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section(String(localized: "Output")) {
                OptionPicker(title: String(localized: "File format"), selection: $settings.imageFormat)
                Toggle(String(localized: "Convert to sRGB"), isOn: $settings.convertToSRGB)
                Toggle(String(localized: "Scale Retina screenshots to 1x"), isOn: $settings.scaleRetinaTo1x)
                Toggle(String(localized: "Add a 1 px border"), isOn: $settings.addBorder)
                Picker(selection: $settings.autoBackgroundPreset) {
                    Text(String(localized: "None")).tag("")
                    ForEach(settings.backgroundPresets) { Text($0.name).tag($0.name) }
                } label: {
                    Text(String(localized: "Automatic background"))
                    Text(String(localized: "Apply a background preset to every screenshot. Create presets in the editor with B. Hold ⇧ while capturing to skip the preset."))
                }
            }
            Section(String(localized: "Screenshot")) {
                Toggle(isOn: $settings.freezeScreen) {
                    Text(String(localized: "Freeze screen during capture"))
                    Text(String(localized: "Useful for menus, hover states, and content that changes while you select an area."))
                }
                Picker(String(localized: "Timer delay"), selection: $settings.selfTimerSeconds) {
                    ForEach([3, 5, 10], id: \.self) { Text(String(format: String(localized: "%@ seconds"), String($0))).tag($0) }
                }
                Toggle(isOn: $settings.showCursorOnScreenshots) {
                    Text(String(localized: "Show pointer in screenshots"))
                    Text(String(localized: "Applies to full screen and timed captures."))
                }
            }
            Section(String(localized: "Window Captures")) {
                Toggle(String(localized: "Include window shadow"), isOn: $settings.windowShadow)
                HStack {
                    Text(String(localized: "Background padding"))
                    Slider(value: $settings.windowPadding, in: 0...160, step: 8)
                    Text("\(Int(settings.windowPadding)) pt").monospacedDigit().frame(width: 50, alignment: .trailing)
                }
                .disabled(settings.windowBackground == .transparent)
                Note(String(localized: "Choose the background in Wallpaper."))
            }
        }
    }
}

// MARK: - Recording

private struct RecordingPane: View {
    @ObservedObject var settings: Settings
    @State private var listenAccess = KeyTap.hasPermission

    var body: some View {
        Form {
            Section(String(localized: "General")) {
                Toggle(String(localized: "Show options before recording (microphone, camera…)"), isOn: $settings.recShowPrepBar)
                Toggle(String(localized: "Show controls while recording"), isOn: $settings.recShowControls)
                Toggle(String(localized: "Remember last selection"), isOn: $settings.recRememberSelection)
                Toggle(String(localized: "Show elapsed time in the menu bar"), isOn: $settings.recTimeInMenuBar)
                Toggle(String(localized: "Dim the screen outside the recording area"), isOn: $settings.recDimScreen)
                Toggle(String(localized: "Countdown (3 s)"), isOn: $settings.recCountdown)
            }
            Section(String(localized: "Cursor")) {
                Toggle(String(localized: "Show cursor"), isOn: $settings.recordShowCursor)
                Toggle(String(localized: "Hide idle cursor"), isOn: $settings.recHideCursorIdle).disabled(!settings.recordShowCursor)
                Toggle(isOn: $settings.recHideCursorTyping) {
                    Text(String(localized: "Hide cursor while typing"))
                    Text(String(localized: "Requires Input Monitoring permission."))
                }
                .disabled(!settings.recordShowCursor)
                Toggle(String(localized: "Highlight clicks"), isOn: $settings.showClicks)
            }
            Section {
                OptionPicker(title: String(localized: "Show keystrokes"), selection: $settings.keystrokeMode)
                if settings.keystrokeMode != .off, !listenAccess {
                    HStack {
                        Note(String(localized: "Requires Input Monitoring permission."))
                        Spacer()
                        Button(String(localized: "Allow…")) {
                            CGRequestListenEventAccess()
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
                            listenAccess = KeyTap.hasPermission
                        }
                    }
                }
            } header: {
                Text(String(localized: "Keystrokes"))
            }
            Section(String(localized: "Video")) {
                Picker(String(localized: "Frames per second"), selection: $settings.recordFPS) {
                    Text(String(localized: "30 fps")).tag(30)
                    Text(String(localized: "60 fps")).tag(60)
                }
                OptionPicker(title: String(localized: "Maximum resolution"), selection: $settings.recMaxResolution)
                Toggle(String(localized: "Scale Retina videos to 1x"), isOn: $settings.recScaleRetinaTo1x)
                Toggle(String(localized: "Show camera in a bubble"), isOn: $settings.recordCamera)
                Picker(String(localized: "Camera"), selection: $settings.recCameraID) {
                    Text(String(localized: "System default")).tag("")
                    ForEach(CaptureDevices.cameras, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                }
                .disabled(!settings.recordCamera)
            }
            Section(String(localized: "Audio")) {
                Toggle(String(localized: "Record system audio"), isOn: $settings.recordSystemAudio)
                Toggle(String(localized: "Record microphone"), isOn: $settings.recordMicrophone)
                Picker(String(localized: "Microphone"), selection: $settings.recMicrophoneID) {
                    Text(String(localized: "System default")).tag("")
                    ForEach(CaptureDevices.microphones, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                }
                .disabled(!settings.recordMicrophone)
                Toggle(String(localized: "Mono audio"), isOn: $settings.recMono)
            }
            Section(String(localized: "GIF")) {
                Picker(String(localized: "Frames per second"), selection: $settings.gifFPS) {
                    ForEach([10, 15, 20, 25, 30], id: \.self) { Text("\($0) fps").tag($0) }
                }
                Picker(String(localized: "Width"), selection: $settings.gifWidth) {
                    ForEach([480, 640, 800, 1024, 1280], id: \.self) { Text($0 == 800 ? String(localized: "800 px (default)") : "\($0) px").tag($0) }
                }
            }
        }
    }
}

// MARK: - Annotation

private struct AnnotatePane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section(String(localized: "Tools")) {
                Toggle(isOn: $settings.inverseArrow) {
                    Text(String(localized: "Reverse arrow direction"))
                    Text(String(localized: "Hold ⌥ (Option) while drawing to reverse."))
                }
                Toggle(String(localized: "Smooth freehand drawing"), isOn: $settings.smoothDrawing)
                Toggle(String(localized: "Add shadows to objects"), isOn: $settings.objectShadow)
                Toggle(isOn: $settings.autoExpandCanvas) {
                    Text(String(localized: "Expand canvas automatically"))
                    Text(String(localized: "The canvas expands to fit anything you draw or move beyond its edges."))
                }
            }
            Section(String(localized: "Window")) {
                Toggle(String(localized: "Always on top"), isOn: $settings.editorAlwaysOnTop)
                Toggle(String(localized: "Show Dock icon"), isOn: $settings.showDockIcon)
            }
        }
    }
}

// MARK: - Advanced

private struct AdvancedPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section(String(localized: "File Name")) {
                Toggle(String(localized: "Ask for a name after each capture"), isOn: $settings.askForName)
                TextField(String(localized: "Name pattern"), text: $settings.fileNamePattern)
                Note(String(format: String(localized: "Use {date}, {time}, and {app}. Example: %@"), Output.baseName(pattern: settings.fileNamePattern)))
                Toggle(isOn: $settings.retinaSuffix) {
                    Text(String(localized: "Append “@2x” to Retina screenshots"))
                    Text(String(localized: "Helps other apps display the image at the right size."))
                }
            }
            Section(String(localized: "Clipboard")) {
                OptionPicker(title: String(localized: "Copy"), selection: $settings.clipboardMode)
            }
            Section(String(localized: "History")) {
                Picker(String(localized: "Keep temporary files for"), selection: $settings.historyDays) {
                    ForEach([1, 3, 7, 30], id: \.self) { Text($0 == 1 ? String(localized: "1 day") : String(format: String(localized: "%lld days"), $0)).tag($0) }
                }
                Button(String(localized: "Clear Recent Items")) { History.clear() }
            }
            Section(String(localized: "Text Recognition")) {
                OptionPicker(title: String(localized: "Language"), selection: $settings.ocrLanguage)
                Toggle(String(localized: "Keep line breaks"), isOn: $settings.ocrKeepLineBreaks)
            }
            Section(String(localized: "All-in-One")) {
                Toggle(String(localized: "Remember last selection"), isOn: $settings.allInOneRemember)
            }
            Section(String(localized: "Pinned Images")) {
                Toggle(String(localized: "Rounded corners"), isOn: $settings.pinRounded)
                Toggle(String(localized: "Shadow"), isOn: $settings.pinShadow)
                Toggle(String(localized: "Border"), isOn: $settings.pinBorder)
            }
            Section {
                Toggle(String(localized: "Enable the URL API (printou://)"), isOn: $settings.urlSchemeAPI)
            } header: {
                Text(String(localized: "API"))
            } footer: {
                Note(String(localized: "Other apps and shortcuts can open URLs like printou://captureArea or printou://recordScreen. Use the action names in Shortcuts."))
            }
        }
    }
}

private struct AboutPane: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 128, height: 128)
            Text(String(localized: "Printou")).font(.largeTitle.bold())
            Text(String(format: String(localized: "Version %@"), Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"))
                .foregroundStyle(.secondary)
            Text(String(localized: "Screen capture and recording for Mac.")).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
