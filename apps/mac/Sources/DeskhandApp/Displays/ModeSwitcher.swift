import AppKit
import Observation
import DeskhandCore

/// Changes display modes so that a bad one can never stick:
/// - the previous mode is written to the settings first (described, not just numbered);
/// - the new mode is applied for this app only, so the system undoes it if the app dies, and made
///   permanent only on Keep;
/// - it comes back after the revert delay unless kept, also when the display dropped out and returned;
/// - a failed revert keeps the safety net, says so and is tried again on the next display change.
@Observable final class ModeSwitcher {
    struct Countdown: Equatable {
        let displayKey: String
        let displayName: String
        let from: Int32
        let to: Int32
        let endsAt: TimeInterval
        var secondsLeft: Int
        /// The display's current id (it changes when the display relinks).
        var display: CGDirectDisplayID
    }

    private(set) var countdown: Countdown?
    private(set) var error: String?
    @ObservationIgnored private let apply: (CGDirectDisplayID, Int32, Bool) -> Bool
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private let schedule: (TimeInterval, @escaping @MainActor () -> Void) -> Void
    @ObservationIgnored private var generation = 0
    /// The displays as last seen (to find a display by key at revert time).
    @ObservationIgnored private var displays: [ManagedDisplay] = []
    /// The countdown ran out while its display was away: revert as soon as it is back.
    @ObservationIgnored private var revertWhenBack = false

    init(
        apply: @escaping (CGDirectDisplayID, Int32, Bool) -> Bool = ModeSwitcher.applyLive,
        store: SettingsStore,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        schedule: @escaping (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, work in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                work()
            }
        }
    ) {
        self.apply = apply
        self.store = store
        self.now = now
        self.schedule = schedule
    }

    func switchMode(to mode: DisplayModeInfo, on display: ManagedDisplay) {
        if let countdown, countdown.displayKey != display.key.id {
            error = String(localized: "Keep or undo the mode of \(countdown.displayName) first.", bundle: .module)
            return
        }
        let sameDisplay = countdown?.displayKey == display.key.id
        let fromNumber = sameDisplay ? countdown?.from : display.currentModeID
        guard let fromNumber else { return }
        let fromMode = display.modes.first { $0.id == fromNumber }
        if !sameDisplay {
            savePending(.init(display: display.key.id, modeNumber: fromNumber, mode: fromMode))
        }
        guard apply(display.id, mode.id, false) else {
            if !sameDisplay { savePending(nil) }
            error = String(localized: "The display did not accept this mode.", bundle: .module)
            return
        }
        error = nil
        remember(display)
        let delay = TimeInterval(store.settings.displays.revertDelay)
        countdown = Countdown(
            displayKey: display.key.id, displayName: display.name, from: fromNumber, to: mode.id,
            endsAt: now() + delay, secondsLeft: Int(delay), display: display.id)
        revertWhenBack = false
        generation += 1
        scheduleTick(generation)
    }

    /// Switches between the mode beside the notch and its 16:10 mode. False when there is no partner.
    @discardableResult
    func switchNotch(on display: ManagedDisplay) -> Bool {
        guard let current = display.currentMode,
              let partner = ModeFiltering.notchPartner(of: current, in: display.modes) else { return false }
        switchMode(to: partner, on: display)
        return true
    }

    func keep() {
        guard let countdown else { return }
        self.countdown = nil
        generation += 1
        if !apply(countdown.display, countdown.to, true) {
            error = String(localized: "The mode could not be made permanent.", bundle: .module)
        }
        savePending(nil)
    }

    func revert() {
        countdown = nil
        generation += 1
        revertPending()
    }

    /// Displays changed: a display that went away keeps its pending revert (its dialog closes); when it
    /// is back — under any id — a revert that is due happens, and a revert that failed is tried again.
    func displaysChanged(_ displays: [ManagedDisplay]) {
        self.displays = displays
        guard let pending = store.settings.displays.pendingRevert else { return }
        let present = displays.first { $0.key.id == pending.display }
        if var countdown, countdown.displayKey == pending.display {
            if let present {
                countdown.display = present.id
                self.countdown = countdown
            } else {
                // The dialog closes; the timer keeps running and reverts once the display is back.
                self.countdown = nil
                revertWhenBack = true
            }
            return
        }
        guard present != nil, countdown == nil else { return }
        revertPending()
    }

    /// After a quit or crash during a countdown: put the previous mode back (now, or when the display
    /// is connected again).
    func launchCheck(_ displays: [ManagedDisplay]) {
        self.displays = displays
        guard store.settings.displays.pendingRevert != nil else { return }
        revertPending()
    }

    private func revertPending() {
        guard let pending = store.settings.displays.pendingRevert else { return }
        guard let display = displays.first(where: { $0.key.id == pending.display }) else {
            revertWhenBack = true
            return
        }
        guard let mode = pending.resolve(in: display.modes), apply(display.id, mode.id, true) else {
            error = String(localized: "The previous mode could not be restored. Trying again.", bundle: .module)
            return
        }
        error = nil
        revertWhenBack = false
        savePending(nil)
    }

    private func remember(_ display: ManagedDisplay) {
        if !displays.contains(where: { $0 === display }) { displays.append(display) }
    }

    private func scheduleTick(_ generation: Int) {
        schedule(1) { [weak self] in
            guard let self, generation == self.generation else { return }
            let left = Int(((countdown?.endsAt ?? now()) - now()).rounded(.up))
            if countdown == nil {
                // The display is away: revert when it is back (displaysChanged does it).
                return
            }
            if left <= 0 { return revert() }
            countdown?.secondsLeft = left
            scheduleTick(generation)
        }
    }

    private func savePending(_ pending: DisplaySettings.PendingRevert?) {
        var settings = store.settings
        settings.displays.pendingRevert = pending
        try? store.save(settings)
        // The safety net must be on disk before the mode changes, not a moment later.
        try? store.flush()
    }

    // MARK: Live

    /// Applies mode number `mode` of `DisplaySystem.systemModes`. Not permanent = for this app only: the
    /// system goes back when the app quits or crashes.
    nonisolated static func applyLive(_ display: CGDirectDisplayID, _ mode: Int32, _ permanent: Bool) -> Bool {
        let modes = DisplaySystem.systemModes(display)
        guard modes.indices.contains(Int(mode)) else { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return false }
        guard CGConfigureDisplayWithDisplayMode(config, display, modes[Int(mode)], nil) == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, permanent ? .permanently : .forAppOnly) == .success
    }
}
