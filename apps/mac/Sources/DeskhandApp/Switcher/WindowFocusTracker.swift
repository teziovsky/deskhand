import AppKit
import ApplicationServices
import DeskhandCore

/// Which windows were used last (most recent first) and which apps were activated last. Follows focus
/// through Accessibility observers on every regular app, plus app activation.
final class WindowFocusTracker {
    static let limit = 300

    private(set) var mru: [UInt32] = []
    private(set) var appActivationOrder: [String] = []
    /// Called when focus moves to another window (the switcher refreshes its sources then).
    var onChange: () -> Void = {}

    /// How an app's focus changes are followed; tests pass fakes.
    struct Registration {
        /// Starts following the app; nil when it does not answer (yet).
        var attach: (pid_t) -> AnyObject?
        var detach: (AnyObject) -> Void
    }

    /// An app that has just launched often does not answer Accessibility yet: it is asked again after these.
    static let retryDelays: [Duration] = [.milliseconds(500), .seconds(1), .seconds(2), .seconds(4), .seconds(8)]

    private let registration: Registration
    private let pause: (Duration) async -> Void
    private var observers: [pid_t: AnyObject] = [:]
    /// Apps being asked again; a quit app leaves the set, which ends its retries.
    private var retrying: Set<pid_t> = []
    private var notificationTokens: [NSObjectProtocol] = []
    private var stopped = false

    init(
        registration: Registration = .live,
        pause: @escaping (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.registration = registration
        self.pause = pause
    }

    func touch(_ id: UInt32) {
        mru.removeAll { $0 == id }
        mru.insert(id, at: 0)
        if mru.count > Self.limit { mru.removeLast(mru.count - Self.limit) }
    }

    func activated(bundleID: String) {
        appActivationOrder.removeAll { $0 == bundleID }
        appActivationOrder.insert(bundleID, at: 0)
    }

    func start() {
        guard notificationTokens.isEmpty else { return }
        stopped = false
        let center = NSWorkspace.shared.notificationCenter
        func on(
            _ name: Notification.Name,
            _ handle: @escaping @MainActor @Sendable (WindowFocusTracker, NSRunningApplication) -> Void
        ) -> NSObjectProtocol {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    if let self, let app { handle(self, app) }
                }
            }
        }
        notificationTokens = [
            on(NSWorkspace.didActivateApplicationNotification) { $0.appActivated($1) },
            on(NSWorkspace.didLaunchApplicationNotification) { $0.observe($1) },
            on(NSWorkspace.didTerminateApplicationNotification) { $0.forget($1) }
        ]
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.forEach(observe)
        if let front = NSWorkspace.shared.frontmostApplication { appActivated(front) }
    }

    func stop() {
        notificationTokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        notificationTokens = []
        stopped = true
        observers.values.forEach(registration.detach)
        observers = [:]
        retrying = []
    }

    private func appActivated(_ app: NSRunningApplication) {
        // An app that was not followed yet (it became a regular app late, or never answered) is now.
        observe(app)
        if let bundleID = app.bundleIdentifier { activated(bundleID: bundleID) }
        focusChanged(pid: app.processIdentifier)
    }

    fileprivate func focusChanged(pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        guard let window = AXWindows.element(app, kAXFocusedWindowAttribute),
              let id = AXWindows.windowID(window) else { return }
        touch(id)
        onChange()
    }

    private func observe(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular else { return }
        observe(pid: app.processIdentifier)
    }

    /// Follows the app's focus changes; an app that does not answer is asked again (`retryDelays`).
    func observe(pid: pid_t) {
        guard !stopped, observers[pid] == nil, !retrying.contains(pid) else { return }
        if attach(pid) { return }
        retrying.insert(pid)
        Task { [weak self] in
            for delay in Self.retryDelays {
                guard let pause = self?.pause else { return }
                await pause(delay)
                // Quit, stopped or followed meanwhile.
                guard let self, retrying.contains(pid) else { return }
                if attach(pid) { break }
            }
            self?.retrying.remove(pid)
        }
    }

    private func attach(_ pid: pid_t) -> Bool {
        guard let observer = registration.attach(pid) else { return false }
        observers[pid] = observer
        retrying.remove(pid)
        Self.active = self
        return true
    }

    var observedPIDs: Set<pid_t> { Set(observers.keys) }

    /// The app quit.
    func forget(pid: pid_t) {
        retrying.remove(pid)
        guard let observer = observers.removeValue(forKey: pid) else { return }
        registration.detach(observer)
        onChange()
    }

    private func forget(_ app: NSRunningApplication) {
        forget(pid: app.processIdentifier)
    }

    /// The tracker the AX callbacks report to (one per app).
    static weak var active: WindowFocusTracker?
}

extension WindowFocusTracker.Registration {
    private final class Observer {
        let observer: AXObserver

        init(_ observer: AXObserver) {
            self.observer = observer
        }
    }

    /// An Accessibility observer for the app's focused and main window, on the main run loop.
    static let live = WindowFocusTracker.Registration(
        attach: { pid in
            var created: AXObserver?
            guard AXObserverCreate(pid, { _, element, _, _ in
                var pid: pid_t = 0
                AXUIElementGetPid(element, &pid)
                MainActor.assumeIsolated { WindowFocusTracker.active?.focusChanged(pid: pid) }
            }, &created) == .success, let observer = created else { return nil }
            let element = AXUIElementCreateApplication(pid)
            // Asked on the main thread: an app that is still starting must not hold it for long.
            AXUIElementSetMessagingTimeout(element, 0.2)
            for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification] {
                let result = AXObserverAddNotification(observer, element, name as CFString, nil)
                // The first refusal is enough: the app does not answer (yet).
                guard result == .success || result == .notificationAlreadyRegistered else { return nil }
            }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
            return Observer(observer)
        },
        detach: { token in
            guard let observer = (token as? Observer)?.observer else { return }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        })
}
