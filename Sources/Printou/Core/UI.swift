import AppKit
import SwiftUI

/// Accept the first click even when the hosting window is inactive.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Ignore clicks on hints over other views.
final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Allow the panel to become key without activating the app so Esc still works.
class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

extension Timer {
    /// Repeat even during a modal dialog or menu tracking, unlike a default-mode scheduled timer.
    static func repeating(every interval: TimeInterval, _ block: @escaping @Sendable (Timer) -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true, block: block)
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}

/// Defer main-thread work without occupying the main queue. If a modal dialog opens,
/// queued blocks and tasks can still run and new captures remain responsive.
enum MainLoop {
    static func run(after delay: TimeInterval = 0, _ action: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated { action() } }
        RunLoop.main.add(timer, forMode: .common)
    }
}

/// Short floating messages such as “Copied”.
@MainActor
enum HUD {
    private static var panel: NSPanel?
    private static var hideWork: DispatchWorkItem?
    private static var text: String?
    /// Current HUD message, if any, for UI tests.
    static var visibleText: String? { panel?.isVisible == true ? text : nil }

    static func show(_ text: String, symbol: String = "checkmark.circle.fill", duration: TimeInterval = 1.8,
                     action: (title: String, run: () -> Void)? = nil) {
        hideWork?.cancel()
        panel?.orderOut(nil)
        self.text = text

        let view = HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
            Text(text).font(.system(size: 14, weight: .medium)).lineLimit(3).frame(maxWidth: 420, alignment: .leading)
            if let action {
                Button(action.title) {
                    action.run()
                    panel?.orderOut(nil)
                }
                .buttonStyle(.glassProminent)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
        .padding(12) // room for the glass glow and shadow

        let hosting = FirstMouseHostingView(rootView: view)
        let size = hosting.fittingSize
        let screen = NSScreen.withMouse().visibleFrame
        let p = NSPanel(
            contentRect: CGRect(x: screen.midX - size.width / 2, y: screen.minY + 90, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = action == nil
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = hosting
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; p.animator().alphaValue = 1 }
        panel = p

        let work = DispatchWorkItem {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; p.animator().alphaValue = 0 }, completionHandler: {
                p.orderOut(nil)
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    static func error(_ text: String) { show(text, symbol: "exclamationmark.triangle.fill", duration: 3) }
}

/// Show Printou in the Dock and ⌘Tab while a regular window such as Settings or an editor is open.
@MainActor
enum AppPresence {
    private static var count = 0

    static func windowOpened() {
        count += 1
        if Settings.shared.showDockIcon, NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
    }

    static func windowClosed() {
        count = max(0, count - 1)
        if count == 0 { NSApp.setActivationPolicy(.accessory) }
    }
}

@MainActor
enum Permissions {
    static var hasScreenCapture: Bool { CGPreflightScreenCaptureAccess() }

    /// Request Screen Recording access. Return true if already granted.
    static func ensureScreenCapture() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let asked = UserDefaults.standard.bool(forKey: "askedScreenCapture")
        UserDefaults.standard.set(true, forKey: "askedScreenCapture")
        if !asked, CGRequestScreenCaptureAccess() { return true }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = String(localized: "Printou needs permission to record the screen")
        alert.informativeText = String(localized: "Open System Settings › Privacy & Security › Screen & System Audio Recording, enable Printou, then reopen the app.")
        alert.addButton(withTitle: String(localized: "Open Settings"))
        alert.addButton(withTitle: String(localized: "Not Now"))
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        return false
    }
}
