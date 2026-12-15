import AppKit
import ServiceManagement
import SwiftUI

/// Quando mostrar a tela de boas-vindas: uma vez, na primeira abertura depois de instalar (ou de atualizar para uma versão que a tem).
enum Welcome {
    static let key = "welcomeShown"

    static func shouldShow(defaults: UserDefaults = .standard) -> Bool { !defaults.bool(forKey: key) }
    static func markShown(defaults: UserDefaults = .standard) { defaults.set(true, forKey: key) }

    /// Os atalhos que valem a pena mostrar logo de cara.
    static let featuredShortcuts: [HotkeyAction] = [.captureArea, .captureWindow, .scrollingCapture, .recordScreen]
}

@MainActor
final class WelcomeWindowController: NSWindowController, NSWindowDelegate {
    private static var shared: WelcomeWindowController?

    static func show() {
        if shared == nil { shared = WelcomeWindowController() }
        guard let shared, let window = shared.window else { return }
        if !window.isVisible {
            AppPresence.windowOpened()
            window.center()
        }
        shared.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Fecha pelos botões da própria tela ("Começar" e "Fazer a primeira captura"): também marca como vista.
    static func finish() {
        Welcome.markShown()
        shared?.window?.close()
    }

    private init() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 760),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: WelcomeView(settings: .shared))
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Fechar pelo botão vermelho conta como "já vi". Encerrar o app com a janela aberta não conta.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        Welcome.markShown()
        return true
    }

    func windowWillClose(_ notification: Notification) { AppPresence.windowClosed() }
}

private struct WelcomeView: View {
    @ObservedObject var settings: Settings
    @State private var hasScreenAccess = Permissions.hasScreenCapture
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(spacing: 12) {
                permissionStep
                shortcutsStep
                startupStep
            }
            .padding(.horizontal, 28)
            Spacer(minLength: 12)
            footer
        }
        .frame(width: 560, height: 760)
        .onReceive(poll) { _ in hasScreenAccess = Permissions.hasScreenCapture }
    }

    // MARK: Partes

    private var header: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
            Text("Bem-vindo ao Printou").font(.system(size: 28, weight: .bold))
            Text("Capture, grave e anote a tela do Mac com um atalho.\nSão três passos para começar.")
                .font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 40).padding(.bottom, 20)
    }

    private var permissionStep: some View {
        StepCard(number: 1, done: hasScreenAccess, title: "Permitir a gravação de tela",
                 text: "Sem essa permissão o macOS não deixa o Printou ver a tela. Tudo fica no seu Mac, nada é enviado.") {
            if hasScreenAccess {
                Label("Permitido", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 13, weight: .semibold))
            } else {
                VStack(alignment: .trailing, spacing: 6) {
                    Button("Permitir…", action: requestScreenAccess).glassButton(prominent: true)
                    Button("Abrir Ajustes do Sistema", action: openPrivacySettings).buttonStyle(.link).font(.system(size: 11))
                }
            }
        } extra: {
            if !hasScreenAccess {
                Text("Depois de ativar, o macOS pode pedir para reabrir o Printou.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private var shortcutsStep: some View {
        StepCard(number: 2, done: false, title: "Conhecer os atalhos",
                 text: "Funcionam em qualquer app. O ícone do Printou fica na barra de menus, no canto superior direito.") {
            Button("Mudar…") { SettingsWindowController.show() }.glassButton()
        } extra: {
            VStack(spacing: 6) {
                ForEach(Welcome.featuredShortcuts) { action in
                    HStack {
                        Text(action.title).font(.system(size: 13))
                        Spacer()
                        KeyCaps(text: settings.hotkeys[action]?.display ?? "—")
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    private var startupStep: some View {
        StepCard(number: 3, done: false, title: "Escolher como usar",
                 text: "Dá para mudar tudo depois, em Ajustes.") {
            EmptyView()
        } extra: {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Abrir ao iniciar o Mac", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                            HUD.error("Não consegui alterar: \(error.localizedDescription)")
                        }
                    }
                HStack {
                    Image(systemName: "folder").foregroundStyle(.secondary)
                    Text("Salvar em").font(.system(size: 13))
                    Text(settings.saveFolder.lastPathComponent).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button("Escolher…", action: chooseFolder).glassButton()
                }
            }
            .padding(.top, 2)
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button("Fazer a primeira captura") {
                    WelcomeWindowController.finish()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { CaptureCoordinator.shared.perform(.captureArea) }
                }
                .glassButton().disabled(!hasScreenAccess)
                Button("Começar") { WelcomeWindowController.finish() }.glassButton(prominent: true)
            }
            .controlSize(.large)
            Text("Microfone, câmera e teclas na gravação: o macOS pergunta só quando você usar.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(.bottom, 26)
    }

    // MARK: Ações

    private func requestScreenAccess() {
        let asked = UserDefaults.standard.bool(forKey: "askedScreenCapture")
        UserDefaults.standard.set(true, forKey: "askedScreenCapture")
        if asked {
            openPrivacySettings() // o macOS só mostra o pedido uma vez; depois é pelos Ajustes
        } else {
            hasScreenAccess = CGRequestScreenCaptureAccess()
        }
    }

    private func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.saveFolder
        panel.prompt = "Escolher"
        if panel.runModal() == .OK, let url = panel.url { settings.saveFolder = url }
    }
}

/// Um passo numerado da tela de boas-vindas: título, texto, um controle à direita e conteúdo extra embaixo.
private struct StepCard<Trailing: View, Extra: View>: View {
    let number: Int
    let done: Bool
    let title: String
    let text: String
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let extra: Extra

    init(number: Int, done: Bool, title: String, text: String,
         @ViewBuilder trailing: () -> Trailing, @ViewBuilder extra: () -> Extra) {
        self.number = number; self.done = done; self.title = title; self.text = text
        self.trailing = trailing(); self.extra = extra()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(done ? Color.green : Color.accentColor).frame(width: 28, height: 28)
                if done {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                } else {
                    Text("\(number)").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 15, weight: .semibold))
                        Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    trailing
                }
                extra
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}

/// O atalho desenhado como teclas (⌃ ⇧ 4).
private struct KeyCaps: View {
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                Text(String(ch))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .frame(minWidth: 22, minHeight: 22)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.1)))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.15)))
            }
        }
    }
}
