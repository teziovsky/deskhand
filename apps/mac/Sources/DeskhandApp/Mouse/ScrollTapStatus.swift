import Foundation
import os

/// Whether the scroll event tap is running, shown on the General and Mouse pages.
@Observable
final class ScrollTapStatus {
    enum Reason: Equatable {
        case accessibilityNotGranted
        case tapCreationFailed
        /// The Mouse module is off; nothing to warn about.
        case switchedOff
    }

    enum State: Equatable {
        case running
        case notRunning(Reason)
    }

    private(set) var state: State = .notRunning(.accessibilityNotGranted)

    private static let log = Logger(subsystem: "com.teziovsky.deskhand", category: "ScrollEventTap")

    var isRunning: Bool { state == .running }

    /// Starts the tap unless it is already running. `start` is only called while Accessibility is granted
    /// (the tap cannot be created without it). Failures are logged once per change of state.
    func attemptStart(accessibilityGranted: Bool, start: () -> Bool) {
        guard !isRunning else { return }
        guard accessibilityGranted else { return update(.notRunning(.accessibilityNotGranted)) }
        update(start() ? .running : .notRunning(.tapCreationFailed))
    }

    /// Accessibility was turned off while the app runs: stops a running tap so a later grant starts it again.
    func permissionRevoked(stop: () -> Void) {
        guard isRunning else { return }
        stop()
        update(.notRunning(.accessibilityNotGranted))
    }

    /// The Mouse module was switched off: stops the tap without a warning.
    func switchedOff(stop: () -> Void) {
        if isRunning { stop() }
        update(.notRunning(.switchedOff))
    }

    /// The first result is logged even when it equals the initial state (e.g. a launch without Accessibility).
    @ObservationIgnored private var hasLogged = false

    private func update(_ newState: State) {
        guard newState != state || !hasLogged else { return }
        hasLogged = true
        if newState != state { state = newState }
        switch newState {
        case .running:
            Self.log.info("Scroll event tap started")
        case .notRunning(.accessibilityNotGranted):
            Self.log.error("Scroll event tap not running: Accessibility permission is not granted")
        case .notRunning(.tapCreationFailed):
            Self.log.error("Scroll event tap not running: CGEvent.tapCreate failed although Accessibility is granted")
        case .notRunning(.switchedOff):
            Self.log.info("Scroll event tap stopped: the Mouse module is off")
        }
    }

    var message: String? {
        guard case .notRunning(let reason) = state, reason != .switchedOff else { return nil }
        let detail = switch reason {
        case .switchedOff: ""

        case .accessibilityNotGranted: String(localized: "Accessibility permission is not granted.", bundle: .module)
        case .tapCreationFailed: String(localized: "The event tap could not be created.", bundle: .module)
        }
        return String(localized: "Scroll handling is not running", bundle: .module) + " — " + detail
    }
}
