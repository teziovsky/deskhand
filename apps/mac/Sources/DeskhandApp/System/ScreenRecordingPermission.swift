import AppKit

/// Screen Recording, needed only for window thumbnails.
@Observable
final class ScreenRecordingPermission {
    private(set) var granted = CGPreflightScreenCaptureAccess()

    func check() {
        let now = CGPreflightScreenCaptureAccess()
        if now != granted { granted = now }
    }

    /// Asks macOS (the first time it shows its prompt) and opens the settings pane where it is turned on.
    func request() {
        if !CGRequestScreenCaptureAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        check()
    }
}
