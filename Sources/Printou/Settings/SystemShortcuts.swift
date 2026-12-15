import AppKit
import Carbon.HIToolbox

/// Troca os atalhos de captura do macOS (⇧⌘3, ⇧⌘4, ⇧⌘5) pelos do Printou, e devolve.
@MainActor
enum SystemShortcuts {
    /// IDs dos atalhos simbólicos do macOS: 28/29 = ⇧⌘3 (salvar/copiar), 30/31 = ⇧⌘4, 184 = ⇧⌘5.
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
        alert.messageText = "Usar ⇧⌘3, ⇧⌘4 e ⇧⌘5 no Printou?"
        var info = "⇧⌘3 vai capturar a tela inteira, ⇧⌘4 uma área e ⇧⌘5 abrir o Tudo em um."
        if macOSShortcutsEnabled { info += " Os atalhos de captura do macOS serão desligados (dá para devolver depois)." }
        if cleanShotRunning { info += "\n\nO CleanShot está aberto e usa as mesmas teclas: feche-o (ou mude os atalhos dele) para o Printou receber essas combinações." }
        alert.informativeText = info
        alert.addButton(withTitle: "Usar no Printou")
        alert.addButton(withTitle: "Cancelar")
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
        HUD.show("⇧⌘3, ⇧⌘4 e ⇧⌘5 agora são do Printou", symbol: "keyboard")
    }

    static func giveBack() {
        setMacOS(enabled: true)
        Settings.shared.resetHotkeys()
        HUD.show("Atalhos de captura devolvidos ao macOS", symbol: "keyboard")
    }

    private static func setMacOS(enabled: Bool) {
        for e in ids {
            let plist = "<dict><key>enabled</key><\(enabled ? "true" : "false")/><key>value</key><dict><key>parameters</key>"
                + "<array><integer>\(e.key)</integer><integer>\(e.code)</integer><integer>\(e.mods)</integer></array>"
                + "<key>type</key><string>standard</string></dict></dict>"
            run("/usr/bin/defaults", ["write", "com.apple.symbolichotkeys", "AppleSymbolicHotKeys", "-dict-add", String(e.id), plist])
        }
        // Aplica sem precisar sair da conta.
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
