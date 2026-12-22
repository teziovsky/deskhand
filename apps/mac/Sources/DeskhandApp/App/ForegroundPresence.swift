import AppKit

/// The app lives in the menu bar (accessory: no Dock icon). macOS (14+) does not let such an app put its window
/// above another app's, e.g. one filling the screen, so while the settings window is open the app is a regular
/// app: Dock icon, in ⌘⇥, and it activates like any other. Closing the window goes back to the menu bar only.
final class ForegroundPresence {
    private let setPolicy: (NSApplication.ActivationPolicy) -> Void
    private let activate: () -> Void
    private var isRegular = false

    init(
        setPolicy: @escaping (NSApplication.ActivationPolicy) -> Void = { _ = NSApp.setActivationPolicy($0) },
        activate: @escaping () -> Void = { NSApp.activate() }
    ) {
        self.setPolicy = setPolicy
        self.activate = activate
    }

    func windowOpened() {
        if !isRegular {
            isRegular = true
            setPolicy(.regular)
        }
        activate()
    }

    func windowClosed() {
        guard isRegular else { return }
        isRegular = false
        setPolicy(.accessory)
    }
}
