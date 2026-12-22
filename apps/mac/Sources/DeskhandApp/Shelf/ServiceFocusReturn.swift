import AppKit
import os

/// macOS activates a Service's provider when the Service runs, so "Add Selected Files to Shelf"
/// took the focus from Finder. The shelf adds in the background: when the app became
/// active because of the Service, the focus goes back to the app that had it.
final class ServiceFocusReturn {
    /// An activation this close to the Service call (before or after it) is the Service's doing.
    static let window: TimeInterval = 1

    private let now: () -> Date
    private let giveBack: (NSRunningApplication) -> Void
    private let later: (@escaping @MainActor () -> Void) -> Void
    private var lastOther: NSRunningApplication?
    private var activatedAt: Date?
    private var pendingUntil: Date?
    private var observation: NSObjectProtocol?

    init(
        now: @escaping () -> Date = Date.init,
        giveBack: @escaping (NSRunningApplication) -> Void = { app in
            NSApp.yieldActivation(to: app)
            app.activate()
        },
        later: @escaping (@escaping @MainActor () -> Void) -> Void = { work in
            DispatchQueue.main.async { MainActor.assumeIsolated { work() } }
        }
    ) {
        self.now = now
        self.giveBack = giveBack
        self.later = later
    }

    private static let log = Logger(subsystem: AppDelegate.bundleIdentifier, category: "ServiceFocus")

    func start() {
        // Apps activated before this one started send no notification.
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { lastOther = front }
        observation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app else { return }
                self?.applicationActivated(app, isSelf: app.processIdentifier == ProcessInfo.processInfo.processIdentifier)
            }
        }
    }

    func applicationActivated(_ app: NSRunningApplication, isSelf: Bool) {
        guard isSelf else {
            lastOther = app
            pendingUntil = nil
            return
        }
        activatedAt = now()
        if let until = pendingUntil, now() <= until {
            pendingUntil = nil
            returnFocus()
        }
    }

    /// The Service added files: give the focus back now, or when the activation it causes arrives.
    func serviceHandled() {
        Self.log.debug("Service handled; active: \(NSApp.isActive), last: \(self.lastOther?.bundleIdentifier ?? "-")")
        if let activatedAt, now().timeIntervalSince(activatedAt) <= Self.window {
            self.activatedAt = nil
            // After the Service call returns, so macOS has finished activating this app.
            later { [weak self] in self?.returnFocus() }
        } else {
            pendingUntil = now().addingTimeInterval(Self.window)
        }
    }

    private func returnFocus() {
        guard let app = lastOther else { return }
        Self.log.debug("Giving the focus back to \(app.bundleIdentifier ?? "-")")
        giveBack(app)
    }
}
