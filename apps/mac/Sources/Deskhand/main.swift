import AppKit
import DeskhandApp

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate.shared
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
