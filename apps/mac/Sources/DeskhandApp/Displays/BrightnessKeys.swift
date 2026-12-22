import AppKit

/// Takes the brightness keys (F1/F2 and the media keys) with a session event tap, so they work on
/// every display; when the app is not running macOS handles them as usual (nothing is remapped).
final class BrightnessKeys {
    nonisolated struct Key: Equatable {
        let up: Bool
        let isDown: Bool
    }

    /// Called on a key press: up or down, fine with ⌥⇧. Returns false when no display could change,
    /// and the key then goes on to macOS (e.g. the pointer is on a monitor without DDC).
    var onStep: (_ up: Bool, _ fine: Bool) -> Bool = { _, _ in false }
    /// Key-ups of presses that macOS got are passed on too.
    private var passedThrough = false
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private static weak var active: BrightnessKeys?

    /// `NX_SYSDEFINED` subtype 8 (aux control buttons): key 2 = brightness up, 3 = down; state 0xA down, 0xB up.
    nonisolated static func decode(subtype: Int16, data1: Int) -> Key? {
        guard subtype == 8 else { return nil }
        let code = (data1 & 0xFFFF_0000) >> 16
        guard code == 2 || code == 3 else { return nil }
        return Key(up: code == 2, isDown: (data1 & 0xFF00) >> 8 == 0xA)
    }

    /// False when the tap cannot be created (no Accessibility yet).
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << 14)  // NX_SYSDEFINED
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, _ in BrightnessKeys.handle(type, event) }, userInfo: nil)
        else { return false }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Self.active = self
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        // Without this the port stays with the window server: one more for every stop and start.
        if let tap { CFMachPortInvalidate(tap) }
        passedThrough = false
        tap = nil
        source = nil
    }

    /// Runs on the main run loop (the tap's source is added there).
    private nonisolated static func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            MainActor.assumeIsolated {
                if let tap = active?.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == 14, let nsEvent = NSEvent(cgEvent: event),
              let key = decode(subtype: nsEvent.subtype.rawValue, data1: nsEvent.data1) else {
            return Unmanaged.passUnretained(event)
        }
        let fine = event.flags.contains(.maskAlternate) && event.flags.contains(.maskShift)
        let consumed = MainActor.assumeIsolated { () -> Bool in
            guard let active else { return false }
            if key.isDown { active.passedThrough = !active.onStep(key.up, fine) }
            return !active.passedThrough
        }
        return consumed ? nil : Unmanaged.passUnretained(event)
    }
}
