import AppKit

/// The app in front, this one aside (its settings window or the switcher panel do not count).
final class FrontmostApp {
    private(set) var bundleID: String?
    var onChange: () -> Void = {}
    private var observer: Any?
    private let ownBundleID = Bundle.main.bundleIdentifier

    func start() {
        guard observer == nil else { return }
        update(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.activated(app) }
        }
    }

    private func activated(_ app: NSRunningApplication?) {
        let before = bundleID
        update(app)
        if bundleID != before { onChange() }
    }

    func stop() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
    }

    private func update(_ app: NSRunningApplication?) {
        guard let id = app?.bundleIdentifier, id != ownBundleID else { return }
        bundleID = id
    }
}
