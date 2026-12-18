import AppKit
import Carbon.HIToolbox

/// Assign macOS screenshot shortcuts (⇧⌘3, ⇧⌘4, ⇧⌘5) to Printou or restore them.
@MainActor
enum SystemShortcuts {
    /// macOS symbolic hotkey IDs are 28/29 for ⇧⌘3 (save/copy), 30/31 for ⇧⌘4, and 184 for ⇧⌘5.
    private static let ids: [(id: Int, key: Int, code: Int, mods: Int)] = [
        (28, 51, 20, 1_179_648), (29, 51, 20, 1_441_792),
        (30, 52, 21, 1_179_648), (31, 52, 21, 1_441_792),
        (184, 53, 23, 1_179_648),
    ]

    static var macOSShortcutsEnabled: Bool {
        guard let dict = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString)
                as? [String: Any] else { return true }
        return ids.contains { entry in
            ((dict[String(entry.id)] as? [String: Any])?["enabled"] as? Bool) ?? true
        }
    }

    static var cleanShotRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { ($0.bundleIdentifier ?? "").lowercased().contains("cleanshot") }
    }

    static func adopt() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Use ⇧⌘3, ⇧⌘4 and ⇧⌘5 in Printou?")
        var info = String(localized: "⇧⌘3 captures the full screen, ⇧⌘4 captures an area, and ⇧⌘5 opens All-in-One.")
        if macOSShortcutsEnabled { info += String(localized: " This disables macOS screenshot shortcuts. You can restore them later.") }
        if cleanShotRunning { info += String(localized: "\n\nCleanShot is running and uses the same keys. Quit it or change its shortcuts so Printou can use these combinations.") }
        alert.informativeText = info
        alert.addButton(withTitle: String(localized: "Use in Printou"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if macOSShortcutsEnabled { setMacOS(enabled: false) }
        let cmdShift = UInt32(cmdKey | shiftKey)
        var hk = Settings.shared.hotkeys
        let wanted: [HotkeyAction: Int] = [.captureFullscreen: kVK_ANSI_3, .captureArea: kVK_ANSI_4, .allInOne: kVK_ANSI_5]
        for (action, key) in wanted {
            let new = Hotkey(keyCode: UInt32(key), modifiers: cmdShift)
            for (other, existing) in hk where existing == new { hk[other] = nil }
            hk[action] = new
        }
        Settings.shared.hotkeys = hk
        HUD.show(String(localized: "Printou now uses ⇧⌘3, ⇧⌘4 and ⇧⌘5"), symbol: "keyboard")
    }

    static func giveBack() {
        setMacOS(enabled: true)
        Settings.shared.resetHotkeys()
        HUD.show(String(localized: "Screenshot shortcuts restored to macOS"), symbol: "keyboard")
    }

    private static func setMacOS(enabled: Bool) {
        for e in ids {
            let plist = "<dict><key>enabled</key><\(enabled ? "true" : "false")/><key>value</key><dict><key>parameters</key>"
                + "<array><integer>\(e.key)</integer><integer>\(e.code)</integer><integer>\(e.mods)</integer></array>"
                + "<key>type</key><string>standard</string></dict></dict>"
            run("/usr/bin/defaults", ["write", "com.apple.symbolichotkeys", "AppleSymbolicHotKeys", "-dict-add", String(e.id), plist])
        }
        // Apply changes without logging out.
        run("/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings", ["-u"])
    }

    private static func run(_ path: String, _ args: [String]) {
        guard FileManager.default.isExecutableFile(atPath: path) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        try? p.run()
        p.waitUntilExit()
    }
}
