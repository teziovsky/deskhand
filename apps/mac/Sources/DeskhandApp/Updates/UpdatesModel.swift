import Foundation
import Observation

/// What the menu and General › Updates show about new versions.
@Observable
final class UpdatesModel {
    struct Hooks {
        var setChecksAutomatically: (Bool) -> Void
        /// Also opens the window of an update that was already found.
        var check: () -> Void
    }

    enum Choice {
        case install, later, skip
    }

    /// `nil` in a build that does not update itself (see `scripts/build-app.sh`).
    @ObservationIgnored private let hooks: Hooks?
    /// The new version waiting to be installed.
    private(set) var availableVersion: String?
    private(set) var checksAutomatically = false
    private(set) var lastCheck: Date?

    init(hooks: Hooks?) {
        self.hooks = hooks
    }

    var isSupported: Bool { hooks != nil }

    func checkNow() {
        hooks?.check()
    }

    func setChecksAutomatically(_ on: Bool) {
        guard let hooks else { return }
        checksAutomatically = on
        hooks.setChecksAutomatically(on)
    }

    // MARK: From the updater

    func refresh(checksAutomatically: Bool, lastCheck: Date?) {
        self.checksAutomatically = checksAutomatically
        self.lastCheck = lastCheck
    }

    func found(_ version: String) {
        availableVersion = version
    }

    func upToDate() {
        availableVersion = nil
    }

    /// Installing keeps the offer: a successful one restarts the app, a failed one can be tried again.
    func chose(_ choice: Choice) {
        if choice == .skip { availableVersion = nil }
    }
}
