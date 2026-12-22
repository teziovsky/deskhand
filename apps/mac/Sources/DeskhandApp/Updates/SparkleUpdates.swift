import AppKit
import Sparkle

/// Sparkle finds, verifies and installs new versions and shows its own windows. On the second launch it asks
/// whether it may check at all; until then, and after a no, nothing goes online unless the user clicks Check Now.
final class SparkleUpdates: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    private(set) var model = UpdatesModel(hooks: nil)
    private var controller: SPUStandardUpdaterController?
    private var automaticChecks: NSKeyValueObservation?

    init(bundle: Bundle = .main) {
        super.init()
        // Only a release build knows where to look.
        guard bundle.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        let controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        // Nothing about the user or the Mac: no version and no language in the requests.
        controller.updater.userAgentString = "Deskhand"
        controller.updater.httpHeaders = ["Accept-Language": "en"]
        model = UpdatesModel(hooks: .init(
            setChecksAutomatically: { controller.updater.automaticallyChecksForUpdates = $0 },
            check: { controller.checkForUpdates(nil) }))
    }

    func start() {
        guard let controller else { return }
        controller.startUpdater()
        // Also changed by the answer to Sparkle's question.
        automaticChecks = controller.updater.observe(\.automaticallyChecksForUpdates) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    private func refresh() {
        guard let updater = controller?.updater else { return }
        model.refresh(
            checksAutomatically: updater.automaticallyChecksForUpdates, lastCheck: updater.lastUpdateCheckDate)
    }

    // MARK: SPUUpdaterDelegate

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        model.found(item.displayVersionString)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        model.upToDate()
    }

    func updater(
        _ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate updateItem: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        switch choice {
        case .install: model.chose(.install)
        case .skip: model.chose(.skip)
        case .dismiss: model.chose(.later)
        @unknown default: model.chose(.later)
        }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        refresh()
    }

    // MARK: SPUStandardUserDriverDelegate

    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// A version found in the background waits in the menu and in General; no window opens over the user's work.
    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        model.found(update.displayVersionString)
    }
}
