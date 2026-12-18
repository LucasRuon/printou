import Carbon.HIToolbox
import Foundation

/// Carbon global shortcuts require no Accessibility permission.
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var installed = false
    /// System uptime of the shortcut being handled, or nil outside the handler.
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
            // Event time includes queueing while the main thread is busy.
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

    /// Return false if another app already uses the shortcut.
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
