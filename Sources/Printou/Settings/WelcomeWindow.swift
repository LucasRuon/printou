import AppKit
import Combine
import ServiceManagement
import SwiftUI

/// Show Welcome once after installation or an upgrade introducing it.
enum Welcome {
    static let key = "welcomeShown"

    static func shouldShow(defaults: UserDefaults = .standard) -> Bool { !defaults.bool(forKey: key) }
    static func markShown(defaults: UserDefaults = .standard) { defaults.set(true, forKey: key) }

    /// Shortcuts featured during onboarding.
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

    /// Both action buttons dismiss Welcome and mark it as seen.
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

    /// The red close button counts as seen. Quitting with the window open does not.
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

    // MARK: Components

    private var header: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
            Text(String(localized: "Welcome to Printou")).font(.system(size: 28, weight: .bold))
            Text(String(localized: "Capture, record, and annotate your Mac screen with a shortcut.\nGet started in three steps."))
                .font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 40).padding(.bottom, 20)
    }

    private var permissionStep: some View {
        StepCard(number: 1, done: hasScreenAccess, title: String(localized: "Allow Screen Recording"),
                 text: String(localized: "macOS requires permission for Printou to see the screen. Everything stays on your Mac.")) {
            if hasScreenAccess {
                Label(String(localized: "Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 13, weight: .semibold))
            } else {
                VStack(alignment: .trailing, spacing: 6) {
                    Button(String(localized: "Allow…"), action: requestScreenAccess).glassButton(prominent: true)
                    Button(String(localized: "Open System Settings"), action: openPrivacySettings).buttonStyle(.link).font(.system(size: 11))
                }
            }
        } extra: {
            if !hasScreenAccess {
                Text(String(localized: "After you grant access, macOS may ask you to reopen Printou."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private var shortcutsStep: some View {
        StepCard(number: 2, done: false, title: String(localized: "Learn the shortcuts"),
                 text: String(localized: "They work in any app. Look for Printou in the menu bar at the top right.")) {
            Button(String(localized: "Change…")) { SettingsWindowController.show() }.glassButton()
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
        StepCard(number: 3, done: false, title: String(localized: "Choose your preferences"),
                 text: String(localized: "You can change these later in Settings.")) {
            EmptyView()
        } extra: {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(String(localized: "Launch at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                            HUD.error(String(format: String(localized: "Couldn’t change setting: %@"), error.localizedDescription))
                        }
                    }
                HStack {
                    Image(systemName: "folder").foregroundStyle(.secondary)
                    Text(String(localized: "Save to")).font(.system(size: 13))
                    Text(settings.saveFolder.lastPathComponent).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button(String(localized: "Choose…"), action: chooseFolder).glassButton()
                }
            }
            .padding(.top, 2)
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button(String(localized: "Take Your First Screenshot")) {
                    WelcomeWindowController.finish()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { CaptureCoordinator.shared.perform(.captureArea) }
                }
                .glassButton().disabled(!hasScreenAccess)
                Button(String(localized: "Get Started")) { WelcomeWindowController.finish() }.glassButton(prominent: true)
            }
            .controlSize(.large)
            Text(String(localized: "macOS asks for microphone, camera, and keystroke permissions only when you use those features."))
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(.bottom, 26)
    }

    // MARK: Actions

    private func requestScreenAccess() {
        let asked = UserDefaults.standard.bool(forKey: "askedScreenCapture")
        UserDefaults.standard.set(true, forKey: "askedScreenCapture")
        if asked {
            openPrivacySettings() // macOS only prompts once, then directs users to Settings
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
        panel.prompt = String(localized: "Choose")
        if panel.runModal() == .OK, let url = panel.url { settings.saveFolder = url }
    }
}

/// A numbered step with a title, description, trailing control and optional content below.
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

/// Shortcut rendered as keycaps (⌃ ⇧ 4).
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
