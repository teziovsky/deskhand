import Foundation
import Observation
import DeskhandCore

/// The modules' on/off switches as the settings window shows them (General page, each page's first row,
/// the sidebar). Saving applies the change at once.
@Observable
final class ModulesModel {
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let switchboard: ModuleSwitchboard
    private var states: [AppModule: Bool] = [:]
    private(set) var saveError: String?
    /// Runs after a module was switched.
    @ObservationIgnored var onChange: () -> Void = {}

    init(store: SettingsStore, switchboard: ModuleSwitchboard) {
        self.store = store
        self.switchboard = switchboard
        refresh()
    }

    /// Modules this build has, in sidebar order.
    var available: [AppModule] { switchboard.available }

    func isEnabled(_ module: AppModule) -> Bool {
        states[module] ?? true
    }

    func setEnabled(_ module: AppModule, _ on: Bool) {
        var settings = store.settings
        settings.setEnabled(module, on)
        do {
            try store.save(settings)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
            return
        }
        refresh()
        switchboard.apply(store.settings)
        onChange()
    }

    /// Re-reads the switches (after the settings file was reloaded).
    func refresh() {
        states = Dictionary(uniqueKeysWithValues: AppModule.allCases.map { ($0, store.settings.isEnabled($0)) })
    }
}
