import ApplicationServices
import AppKit

/// A running poll; `cancel` stops it.
struct PollHandle {
    let cancel: () -> Void
}

/// Starts a repeating poll on the main thread. Injected so tests can fire ticks by hand.
struct PollScheduler {
    let schedule: (_ interval: TimeInterval, _ tick: @escaping @MainActor () -> Void) -> PollHandle

    static let timer = PollScheduler { interval, tick in
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { tick() }
        }
        return PollHandle { timer.invalidate() }
    }
}

/// Accessibility permission status. Polls every 2 s (0.5 s with `fastPolling`) for as long as the app runs:
/// while it is missing to notice the grant, afterwards to notice the user turning it off again.
/// `onUpdate` runs after every check (the owner retries the scroll tap from it).
@Observable
final class Permissions {
    private(set) var accessibility = false

    /// Runs after each check (poll or request), once the value is up to date.
    @ObservationIgnored var onUpdate: () -> Void = {}
    /// Polls every 0.5 s instead of 2 s, e.g. while the user is granting the permission.
    @ObservationIgnored var fastPolling = false {
        didSet {
            guard fastPolling != oldValue, poll != nil else { return startPollingIfNeeded() }
            stopPolling()
            startPollingIfNeeded()
        }
    }

    @ObservationIgnored private let isTrusted: () -> Bool
    @ObservationIgnored private let requestTrust: () -> Bool
    @ObservationIgnored private let scheduler: PollScheduler
    @ObservationIgnored private var poll: PollHandle?

    init(
        isTrusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        requestTrust: @escaping () -> Bool = Permissions.promptForAccessibility,
        scheduler: PollScheduler = .timer
    ) {
        self.isTrusted = isTrusted
        self.requestTrust = requestTrust
        self.scheduler = scheduler
        check()
        startPollingIfNeeded()
    }

    /// Shows the system prompt (which also adds the app to the Accessibility list) and updates the value.
    func requestAccessibility() {
        update(requestTrust())
        startPollingIfNeeded()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Reads the current state and notifies.
    func check() {
        update(isTrusted())
    }

    func startPollingIfNeeded() {
        guard poll == nil else { return }
        poll = scheduler.schedule(fastPolling ? 0.5 : 2) { [weak self] in self?.check() }
    }

    private func update(_ granted: Bool) {
        if accessibility != granted { accessibility = granted }
        onUpdate()
    }

    private func stopPolling() {
        poll?.cancel()
        poll = nil
    }

    private nonisolated static func promptForAccessibility() -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}
