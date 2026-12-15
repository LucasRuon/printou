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
        window.title = "Ajustes do Printou"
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
        case .general: "Geral"
        case .shortcuts: "Atalhos"
        case .quickAccess: "Acesso rápido"
        case .wallpaper: "Papel de parede"
        case .screenshots: "Capturas"
        case .recording: "Gravação de tela"
        case .annotate: "Anotar"
        case .advanced: "Avançado"
        case .about: "Sobre"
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

// MARK: - Componentes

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

// MARK: - Geral

private struct GeneralPane: View {
    @ObservedObject var settings: Settings
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("App") {
                Toggle("Abrir ao iniciar o Mac", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                            HUD.error("Não consegui alterar: \(error.localizedDescription)")
                        }
                    }
                Toggle("Mostrar ícone na barra de menus", isOn: $settings.showMenuBarIcon)
                if !settings.showMenuBarIcon {
                    Note("Sem o ícone, abra o Printou de novo (pelo Spotlight ou Aplicativos) para ver os Ajustes.")
                }
            }
            Section("Captura") {
                Toggle("Ocultar ícones da mesa ao capturar", isOn: $settings.hideDesktopIcons)
                Note("O papel de parede usado para cobrir os ícones é o da sua mesa.")
            }
            Section("Sons") {
                Toggle("Tocar sons", isOn: $settings.playSound)
                HStack {
                    OptionPicker(title: "Som do obturador", selection: $settings.shutterSound)
                    Button { Sound.sound(settings.shutterSound)?.play() } label: { Image(systemName: "play.fill") }
                        .buttonStyle(.borderless)
                        .help("Ouvir")
                }
                .disabled(!settings.playSound)
            }
            Section {
                HStack {
                    Text("Local de exportação")
                    Spacer()
                    Label(settings.saveFolder.lastPathComponent, systemImage: "folder.fill").foregroundStyle(.secondary)
                    Button("Escolher…") { chooseFolder() }
                }
            } header: {
                Text("Exportação")
            } footer: {
                Note("Pasta usada ao salvar pelo acesso rápido, depois da captura e nas outras ações de salvar.")
            }
            Section {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                    GridRow {
                        Text("Ação").foregroundStyle(.secondary)
                        Text("Captura").foregroundStyle(.secondary).gridColumnAlignment(.center)
                        Text("Gravação").foregroundStyle(.secondary).gridColumnAlignment(.center)
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    row("Mostrar acesso rápido", $settings.showQuickAccess, $settings.afterRecQuickAccess)
                    row("Copiar para a área de transferência", $settings.copyToClipboard, $settings.afterRecCopy)
                    row("Salvar", $settings.saveToFile, $settings.afterRecSave)
                    row("Abrir o editor de anotação", $settings.afterShotAnnotate, nil)
                    row("Fixar na tela", $settings.afterShotPin, nil)
                    row("Abrir o editor de vídeo", nil, $settings.afterRecEditor)
                }
            } header: {
                Text("Depois de capturar")
            } footer: {
                Note("Escolha o que acontece depois de uma captura de tela ou gravação.")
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

// MARK: - Atalhos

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
                            Text("Atalhos do macOS (⇧⌘3, ⇧⌘4, ⇧⌘5)")
                            Text(SystemShortcuts.macOSShortcutsEnabled ? "Hoje são do macOS." : "Desligados no macOS: podem ser usados pelo Printou.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Usar no Printou") { SystemShortcuts.adopt() }
                        Button("Devolver ao macOS") { SystemShortcuts.giveBack() }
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
                    if matches("tamanho") {
                        HStack { Text("Aumentar tamanho da ferramenta"); Spacer(); KeyCap("=") }
                        HStack { Text("Diminuir tamanho da ferramenta"); Spacer(); KeyCap("-") }
                    }
                } header: {
                    Text("Ferramentas do editor")
                } footer: {
                    Note("Teclas de uma letra, usadas com o editor aberto.")
                }
            }
            Section {
                Button("Restaurar padrões") { settings.resetHotkeys() }
            } footer: {
                Note("Clique num atalho e pressione a nova combinação. ⌫ apaga, Esc cancela. Para usar ⌘⇧3/⌘⇧4, desative antes os atalhos de captura do macOS em Ajustes do Sistema › Teclado › Atalhos.")
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Buscar atalhos")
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

/// Botão que grava uma combinação de teclas.
struct ShortcutRecorder: View {
    @Binding var hotkey: Hotkey?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button { recording ? stop() : start() } label: {
            Text(recording ? "Pressione o atalho…" : (hotkey?.display ?? "Gravar atalho"))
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
        HotKeyCenter.shared.unregisterAll() // senão o atalho atual dispara em vez de ser gravado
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

// MARK: - Acesso rápido

private struct QuickAccessPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section("Aparência") {
                OptionPicker(title: "Posição na tela", selection: $settings.qaPosition)
                Toggle(isOn: $settings.qaFollowActiveScreen) {
                    Text("Ir para a tela ativa")
                    Text("A tela ativa é aquela onde está o cursor.")
                }
                Slider(value: $settings.qaSize, in: 0.6...1.6, step: 0.2) { Text("Tamanho da miniatura") }
            }
            Section("Comportamento") {
                Toggle("Fechar sozinho", isOn: $settings.qaAutoClose)
                OptionPicker(title: "Ação", selection: $settings.qaAutoCloseAction).disabled(!settings.qaAutoClose)
                Picker("Intervalo", selection: $settings.qaAutoCloseInterval) {
                    ForEach([5.0, 10, 15, 30, 60], id: \.self) { Text("\(Int($0)) segundos").tag($0) }
                }
                .disabled(!settings.qaAutoClose)
            }
            Section {
                Toggle(isOn: $settings.qaCloseAfterDrag) {
                    Text("Fechar depois de arrastar")
                    Text("Segure ⌥ (option) para manter a miniatura depois de arrastar.")
                }
                Picker(selection: $settings.qaSaveAsks) {
                    Text("Salvar no local de exportação").tag(false)
                    Text("Perguntar onde salvar").tag(true)
                } label: {
                    Text("Botão Salvar")
                    Text("Segure ⌥ (option) para usar a outra opção.")
                }
            }
        }
    }
}

// MARK: - Papel de parede

private struct WallpaperPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section {
                OptionPicker(title: "Fundo", selection: $settings.windowBackground)
                if settings.windowBackground == .custom {
                    HStack {
                        Text(settings.customWallpaperPath.isEmpty ? "Nenhuma imagem" : URL(fileURLWithPath: settings.customWallpaperPath).lastPathComponent)
                            .foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Button("Escolher imagem…") {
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
                Text("Fundo das capturas de janela")
            } footer: {
                Note("Segure ⇧ (shift) ao capturar uma janela para sair com fundo transparente. Com \"Imagem personalizada\", a mesma imagem cobre os ícones da mesa quando essa opção está ligada em Geral.")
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

// MARK: - Capturas

private struct ScreenshotsPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section("Saída") {
                OptionPicker(title: "Formato do arquivo", selection: $settings.imageFormat)
                Toggle("Converter para o perfil sRGB", isOn: $settings.convertToSRGB)
                Toggle("Reduzir capturas Retina para 1x", isOn: $settings.scaleRetinaTo1x)
                Toggle("Adicionar borda de 1 px", isOn: $settings.addBorder)
                Picker(selection: $settings.autoBackgroundPreset) {
                    Text("Nenhum").tag("")
                    ForEach(settings.backgroundPresets) { Text($0.name).tag($0.name) }
                } label: {
                    Text("Fundo automático")
                    Text("Aplica um preset da ferramenta de fundo a todas as capturas. Crie presets no editor (tecla B). Segure ⇧ ao capturar para não aplicar.")
                }
            }
            Section("Captura") {
                Toggle(isOn: $settings.freezeScreen) {
                    Text("Congelar a tela ao capturar")
                    Text("Útil para pegar menus, estados de hover e conteúdo que muda enquanto você seleciona.")
                }
                Picker("Intervalo do timer", selection: $settings.selfTimerSeconds) {
                    ForEach([3, 5, 10], id: \.self) { Text("\($0) segundos").tag($0) }
                }
                Toggle(isOn: $settings.showCursorOnScreenshots) {
                    Text("Mostrar o cursor nas capturas")
                    Text("Vale para tela inteira e timer.")
                }
                Toggle("Mostrar coordenadas", isOn: $settings.showCoordinates)
            }
            Section("Capturas de janela") {
                Toggle("Capturar a sombra da janela", isOn: $settings.windowShadow)
                HStack {
                    Text("Margem do fundo")
                    Slider(value: $settings.windowPadding, in: 0...160, step: 8)
                    Text("\(Int(settings.windowPadding)) pt").monospacedDigit().frame(width: 50, alignment: .trailing)
                }
                .disabled(settings.windowBackground == .transparent)
                Note("O fundo é escolhido em Papel de parede.")
            }
            Section("Mira") {
                Toggle("Mostrar linhas de mira", isOn: $settings.crosshair)
                Toggle("Mostrar lupa", isOn: $settings.magnifier)
            }
        }
    }
}

// MARK: - Gravação

private struct RecordingPane: View {
    @ObservedObject var settings: Settings
    @State private var listenAccess = KeyTap.hasPermission

    var body: some View {
        Form {
            Section("Geral") {
                Toggle("Mostrar opções antes de gravar (microfone, câmera…)", isOn: $settings.recShowPrepBar)
                Toggle("Mostrar controles durante a gravação", isOn: $settings.recShowControls)
                Toggle("Lembrar a última seleção", isOn: $settings.recRememberSelection)
                Toggle("Mostrar o tempo na barra de menus", isOn: $settings.recTimeInMenuBar)
                Toggle("Escurecer a tela fora da área", isOn: $settings.recDimScreen)
                Toggle("Contagem regressiva (3 s)", isOn: $settings.recCountdown)
            }
            Section("Cursor") {
                Toggle("Mostrar o cursor", isOn: $settings.recordShowCursor)
                Toggle("Esconder o cursor parado", isOn: $settings.recHideCursorIdle).disabled(!settings.recordShowCursor)
                Toggle(isOn: $settings.recHideCursorTyping) {
                    Text("Esconder o cursor ao digitar")
                    Text("Precisa da permissão Monitoramento de Entrada.")
                }
                .disabled(!settings.recordShowCursor)
                Toggle("Destacar cliques", isOn: $settings.showClicks)
            }
            Section {
                OptionPicker(title: "Mostrar teclas", selection: $settings.keystrokeMode)
                if settings.keystrokeMode != .off, !listenAccess {
                    HStack {
                        Note("Precisa da permissão Monitoramento de Entrada.")
                        Spacer()
                        Button("Permitir…") {
                            CGRequestListenEventAccess()
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
                            listenAccess = KeyTap.hasPermission
                        }
                    }
                }
            } header: {
                Text("Teclas")
            }
            Section("Vídeo") {
                Picker("Quadros por segundo", selection: $settings.recordFPS) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                OptionPicker(title: "Resolução máxima", selection: $settings.recMaxResolution)
                Toggle("Reduzir vídeos Retina para 1x", isOn: $settings.recScaleRetinaTo1x)
                Toggle("Mostrar a câmera numa bolha", isOn: $settings.recordCamera)
                Picker("Câmera", selection: $settings.recCameraID) {
                    Text("Padrão do sistema").tag("")
                    ForEach(CaptureDevices.cameras, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                }
                .disabled(!settings.recordCamera)
            }
            Section("Áudio") {
                Toggle("Gravar áudio do sistema", isOn: $settings.recordSystemAudio)
                Toggle("Gravar microfone", isOn: $settings.recordMicrophone)
                Picker("Microfone", selection: $settings.recMicrophoneID) {
                    Text("Padrão do sistema").tag("")
                    ForEach(CaptureDevices.microphones, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                }
                .disabled(!settings.recordMicrophone)
                Toggle("Áudio em mono", isOn: $settings.recMono)
            }
            Section("GIF") {
                Picker("Quadros por segundo", selection: $settings.gifFPS) {
                    ForEach([10, 15, 20, 25, 30], id: \.self) { Text("\($0) fps").tag($0) }
                }
                Picker("Largura", selection: $settings.gifWidth) {
                    ForEach([480, 640, 800, 1024, 1280], id: \.self) { Text("\($0) px\($0 == 800 ? " (padrão)" : "")").tag($0) }
                }
            }
        }
    }
}

// MARK: - Anotar

private struct AnnotatePane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section("Ferramentas") {
                Toggle(isOn: $settings.inverseArrow) {
                    Text("Inverter a direção da seta")
                    Text("Segure ⌥ (option) ao desenhar para inverter.")
                }
                Toggle("Suavizar o desenho à mão", isOn: $settings.smoothDrawing)
                Toggle("Sombra nos objetos", isOn: $settings.objectShadow)
                Toggle(isOn: $settings.autoExpandCanvas) {
                    Text("Expandir a tela automaticamente")
                    Text("Se você desenhar ou mover algo para fora, a imagem cresce para caber.")
                }
            }
            Section("Janela") {
                Toggle("Sempre na frente", isOn: $settings.editorAlwaysOnTop)
                Toggle("Mostrar ícone no Dock", isOn: $settings.showDockIcon)
            }
        }
    }
}

// MARK: - Avançado

private struct AdvancedPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section("Nome do arquivo") {
                Toggle("Perguntar o nome a cada captura", isOn: $settings.askForName)
                TextField("Padrão do nome", text: $settings.fileNamePattern)
                Note("Use {data}, {hora} e {app}. Exemplo agora: \(Output.baseName(pattern: settings.fileNamePattern))")
                Toggle(isOn: $settings.retinaSuffix) {
                    Text("Adicionar \"@2x\" às capturas Retina")
                    Text("Ajuda outros apps a mostrar a imagem no tamanho certo.")
                }
            }
            Section("Área de transferência") {
                OptionPicker(title: "Copiar", selection: $settings.clipboardMode)
            }
            Section("Histórico") {
                Picker("Guardar arquivos temporários por", selection: $settings.historyDays) {
                    ForEach([1, 3, 7, 30], id: \.self) { Text("\($0) dia\($0 == 1 ? "" : "s")").tag($0) }
                }
                Button("Limpar lista de recentes") { History.clear() }
            }
            Section("Reconhecimento de texto") {
                OptionPicker(title: "Idioma", selection: $settings.ocrLanguage)
                Toggle("Manter quebras de linha", isOn: $settings.ocrKeepLineBreaks)
            }
            Section("Tudo em um") {
                Toggle("Lembrar a última seleção", isOn: $settings.allInOneRemember)
            }
            Section("Imagens fixadas") {
                Toggle("Cantos arredondados", isOn: $settings.pinRounded)
                Toggle("Sombra", isOn: $settings.pinShadow)
                Toggle("Borda", isOn: $settings.pinBorder)
            }
            Section {
                Toggle("Permitir a API por URL (printou://)", isOn: $settings.urlSchemeAPI)
            } header: {
                Text("API")
            } footer: {
                Note("Com isso ligado, outros apps e atalhos podem abrir, por exemplo, printou://captureArea ou printou://recordScreen. Os nomes são os das ações em Atalhos.")
            }
        }
    }
}

private struct AboutPane: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 128, height: 128)
            Text("Printou").font(.largeTitle.bold())
            Text("Versão \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                .foregroundStyle(.secondary)
            Text("App pessoal de captura e gravação de tela.").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
