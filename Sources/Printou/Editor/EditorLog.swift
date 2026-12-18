import AppKit
import os

/// Log what blocked the editor if a window stops responding.
/// Exclude filenames, typed text and images. Inspect with
/// `/usr/bin/log show --last 1h --predicate 'subsystem == "app.printou.Printou"'`
@MainActor
enum EditorLog {
    private static let logger = Logger(subsystem: "app.printou.Printou", category: "editor")

    /// Only log known Printou alert titles. Report other dialogs by window class alone.
    private static let knownTitles: Set<String> = [
        String(localized: "Save changes?"), String(localized: "Preset Name"), String(localized: "Clear history?"), String(localized: "Capture Name"), String(localized: "An interrupted recording is available"),
        String(localized: "Printou needs permission to record the screen"), String(localized: "Use ⇧⌘3, ⇧⌘4 and ⇧⌘5 in Printou?"),
    ]

    /// Log each editor click once. Sheets and panels have separate windows.
    static func click(_ event: NSEvent) {
        guard let window = event.window, let editor = window.windowController as? EditorWindowController else { return }
        let active = window.isKeyWindow ? "yes" : "no"
        // An attached sheet also blocks its editor.
        let modal = (NSApp.modalWindow ?? window.attachedSheet).map(describe) ?? "none"
        let selector = NSApp.windows.contains { $0 is OverlayWindow && $0.isVisible } ? "yes" : "no"
        logger.notice("click window=\(window.windowNumber, privacy: .public) tool=\(editor.doc.tool.rawValue, privacy: .public) active=\(active, privacy: .public) modal=\(modal, privacy: .public) selector=\(selector, privacy: .public)")
    }

    static func close(window: NSWindow, asked: Bool) {
        logger.notice("close window=\(window.windowNumber, privacy: .public) result=\(asked ? "asked" : "closed", privacy: .public)")
    }

    private static func describe(_ dialog: NSWindow) -> String {
        let name = String(describing: type(of: dialog))
        guard let title = fixedTitle(in: dialog.contentView) else { return name }
        return "\(name) \"\(title)\""
    }

    private static func fixedTitle(in view: NSView?) -> String? {
        guard let view else { return nil }
        if let field = view as? NSTextField, !field.isEditable, knownTitles.contains(field.stringValue) { return field.stringValue }
        for sub in view.subviews { if let title = fixedTitle(in: sub) { return title } }
        return nil
    }
}

/// While a modal dialog is open, AppKit drops editor clicks before sendEvent or event monitors.
/// Dequeuing is the only point where every click passes exactly once.
final class PrintouApplication: NSApplication {
    override func nextEvent(matching mask: NSEvent.EventTypeMask, until expiration: Date?, inMode mode: RunLoop.Mode,
                            dequeue: Bool) -> NSEvent? {
        let event = super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: dequeue)
        if dequeue, let event, event.type == .leftMouseDown { EditorLog.click(event) }
        return event
    }
}
