import Carbon.HIToolbox
import DeskhandCore

/// A system-wide shortcut through Carbon's `RegisterEventHotKey`, which needs no permission.
/// Reports both press and release (release is for Plan 2b's hold gesture).
final class HotKey {
    private struct Handlers {
        let pressed: () -> Void
        let released: () -> Void
    }

    private static var handlers: [UInt32: Handlers] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false
    private static let signature: OSType = 0x545A_5348 // "TZSH"

    private let id: UInt32
    private let reference: EventHotKeyRef

    /// Nil when the combination cannot be registered (taken by the system or this app).
    init?(combo: KeyCombo, pressed: @escaping () -> Void, released: @escaping () -> Void = {}) {
        Self.installHandlerIfNeeded()
        let id = Self.nextID
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode, combo.modifiers, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else { return nil }
        Self.nextID += 1
        self.id = id
        self.reference = reference
        Self.handlers[id] = Handlers(pressed: pressed, released: released)
    }

    isolated deinit {
        UnregisterEventHotKey(reference)
        Self.handlers[id] = nil
    }

    private static func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var types = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            // Carbon delivers hot key events on the main thread.
            MainActor.assumeIsolated {
                guard let handlers = HotKey.handlers[hotKeyID.id] else { return }
                if pressed { handlers.pressed() } else { handlers.released() }
            }
            return noErr
        }, types.count, &types, nil, nil)
    }
}
