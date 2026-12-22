import AppKit
import DeskhandCore

/// Which swipes macOS itself uses (System Settings › Trackpad › More Gestures), so the gestures page can warn
/// that both would run. Read from the trackpad and Dock preferences.
struct SystemGestures {
    enum Use: Equatable {
        case switchSpaces, swipePages, missionControl, appExpose

        var title: String {
            switch self {
            case .switchSpaces: String(localized: "switch Spaces and full-screen apps", bundle: .module)
            case .swipePages: String(localized: "swipe between pages", bundle: .module)
            case .missionControl: String(localized: "Mission Control", bundle: .module)
            case .appExpose: String(localized: "App Exposé", bundle: .module)
            }
        }
    }

    private static let trackpadDomains = [
        "com.apple.AppleMultitouchTrackpad", "com.apple.driver.AppleBluetoothMultitouch.trackpad"
    ]

    private let read: (_ domain: String, _ key: String) -> Int?

    init(read: @escaping (_ domain: String, _ key: String) -> Int?) {
        self.read = read
    }

    static let live = SystemGestures { domain, key in
        guard let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) else { return nil }
        return (value as? NSNumber)?.intValue
    }

    /// What macOS does with this swipe, or nil when it does nothing.
    func systemUse(of gesture: SwipeGesture) -> Use? {
        let three = gesture.fingers == 3
        switch gesture.direction {
        case .left, .right:
            // 3 fingers: 0 off, 1 pages, 2 Spaces (macOS default off); 4 fingers: 2 Spaces (default on).
            let key = three ? "TrackpadThreeFingerHorizSwipeGesture" : "TrackpadFourFingerHorizSwipeGesture"
            switch trackpadValue(key) ?? (three ? 0 : 2) {
            case 1 where three: return .swipePages
            case 0: return nil
            default: return .switchSpaces
            }
        case .up, .down:
            let key = three ? "TrackpadThreeFingerVertSwipeGesture" : "TrackpadFourFingerVertSwipeGesture"
            guard (trackpadValue(key) ?? (three ? 0 : 2)) != 0 else { return nil }
            if gesture.direction == .up {
                return (read("com.apple.dock", "showMissionControlGestureEnabled") ?? 1) != 0 ? .missionControl : nil
            }
            return (read("com.apple.dock", "showAppExposeGestureEnabled") ?? 0) != 0 ? .appExpose : nil
        }
    }

    /// Either trackpad domain having the gesture on counts (built-in and Magic Trackpad share the setting).
    private func trackpadValue(_ key: String) -> Int? {
        let values = Self.trackpadDomains.compactMap { read($0, key) }
        return values.isEmpty ? nil : values.max()
    }

    static func openTrackpadSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
