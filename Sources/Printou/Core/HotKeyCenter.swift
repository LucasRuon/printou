import Carbon.HIToolbox
import Foundation

/// Atalhos globais via Carbon (`RegisterEventHotKey`). Não exigem permissão de Acessibilidade.
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var installed = false
    /// Instante (`systemUptime`) do atalho cujo handler está rodando agora; `nil` fora dele.
    private(set) var pressTime: TimeInterval?
    private let signature: OSType = 0x5052_5455 // "PRTU"

    private func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
            )
            guard status == noErr else { return status }
            let id = hotKeyID.id
            // A hora do evento conta a espera na fila, quando a janela principal está ocupada.
            let now = ProcessInfo.processInfo.systemUptime, time = GetEventTime(event)
            let pressed = time > 0 && time <= now && now - time < 2 ? time : now
            MainLoop.run { HotKeyCenter.shared.fire(id, pressedAt: pressed) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    private func fire(_ id: UInt32, pressedAt time: TimeInterval) {
        pressTime = time
        defer { pressTime = nil }
        handlers[id]?()
    }

    /// Retorna `false` quando o atalho já está em uso por outro app.
    @discardableResult
    func register(id: UInt32, hotkey: Hotkey, handler: @escaping () -> Void) -> Bool {
        installIfNeeded()
        unregister(id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            hotkey.keyCode, hotkey.modifiers, EventHotKeyID(signature: signature, id: id),
            GetApplicationEventTarget(), 0, &ref
        )
        guard status == noErr, let ref else { return false }
        refs[id] = ref
        handlers[id] = handler
        return true
    }

    func unregister(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        handlers[id] = nil
    }

    func unregisterAll() {
        for id in Array(refs.keys) { unregister(id: id) }
    }
}
