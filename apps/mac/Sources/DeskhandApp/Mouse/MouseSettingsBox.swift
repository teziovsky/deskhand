import Synchronization
import DeskhandCore

/// Thread-safe holder for the live mouse settings, read from the scroll tap thread
/// and the main thread (HID device application), written from the main thread.
nonisolated final class MouseSettingsBox: Sendable {
    private let settings: Mutex<MouseSettings>

    init(_ initial: MouseSettings) {
        settings = Mutex(initial)
    }

    func get() -> MouseSettings {
        settings.withLock { $0 }
    }

    func set(_ newSettings: MouseSettings) {
        settings.withLock { $0 = newSettings }
    }
}
