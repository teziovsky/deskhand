import Foundation

/// The show/hide shortcut's gestures, from press and release times: press = toggle, hold ≥ 1 s =
/// bring back the last removed items, a second press within 0.35 s of the first release = save the
/// clipboard. A plain press toggles on release, so the first press of a double press has already
/// toggled by the time the second one comes.
nonisolated struct ShortcutGesture {
    enum Action: Equatable { case toggle, restore, saveClipboard }

    static let holdDuration: TimeInterval = 1.0
    static let doublePressWindow: TimeInterval = 0.35

    private var pressedAt: TimeInterval?
    private var lastToggleRelease: TimeInterval?
    private var holdFired = false
    private var isDoublePress = false

    mutating func pressed(at time: TimeInterval) -> Action? {
        holdFired = false
        if let last = lastToggleRelease, time - last <= Self.doublePressWindow {
            lastToggleRelease = nil
            isDoublePress = true
            pressedAt = nil
            return .saveClipboard
        }
        isDoublePress = false
        pressedAt = time
        return nil
    }

    /// Called while the key is down (a timer started on press).
    mutating func tick(at time: TimeInterval) -> Action? {
        guard let pressedAt, !holdFired, time - pressedAt >= Self.holdDuration else { return nil }
        holdFired = true
        return .restore
    }

    mutating func released(at time: TimeInterval) -> Action? {
        defer { pressedAt = nil }
        if isDoublePress {
            isDoublePress = false
            return nil
        }
        guard let pressedAt, !holdFired else {
            lastToggleRelease = nil
            return nil
        }
        // Held long enough but the timer was late: still a hold, never a toggle.
        if time - pressedAt >= Self.holdDuration {
            lastToggleRelease = nil
            return .restore
        }
        lastToggleRelease = time
        return .toggle
    }
}
