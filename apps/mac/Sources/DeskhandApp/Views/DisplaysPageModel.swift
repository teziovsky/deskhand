import Observation
import DeskhandCore

/// The Displays page and each display's page: shared settings, mode filters, notch, presets.
@Observable final class DisplaysPageModel {
    struct Hooks {
        /// Blue light, keys and overlay follow the saved settings.
        var settingsChanged: (DisplaySettings) -> Void = { _ in }
    }

    static let revertDelays = [15, 30]

    let manager: DisplayManager
    let switcher: ModeSwitcher
    let presets: PresetController
    /// Shows the filter's write errors on the page.
    var blueLight: BlueLightFilter?
    private(set) var settings: DisplaySettings
    /// Display keys of the pushed pages (one level: a display's page).
    private(set) var path: [String] = []
    private(set) var presetError: String?
    private(set) var saveError: String?
    @ObservationIgnored private var forward: [String] = []
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let hooks: Hooks

    init(store: SettingsStore, manager: DisplayManager, switcher: ModeSwitcher, presets: PresetController,
         hooks: Hooks) {
        self.store = store
        self.manager = manager
        self.switcher = switcher
        self.presets = presets
        self.hooks = hooks
        settings = store.settings.displays
    }

    // MARK: Shared settings

    func setLinked(_ on: Bool) {
        manager.setLinked(on)
        settings = store.settings.displays
        hooks.settingsChanged(settings)
    }

    func setKeysTarget(_ target: KeysTarget) { update { $0.keysTarget = target } }
    func setShowOverlay(_ on: Bool) { update { $0.showOverlay = on } }
    func setBrightnessKeys(_ on: Bool) { update { $0.brightnessKeys = on } }
    func setShowInMenu(_ on: Bool) { update { $0.showInMenu = on } }
    func setBlueLight(_ on: Bool) { update { $0.blueLight.enabled = on } }
    func setStrength(_ value: Double) { update { $0.blueLight.strength = min(max(value, 0), 1) } }
    func setRevertDelay(_ seconds: Int) { update { $0.revertDelay = seconds } }

    func blueLightOn(for display: ManagedDisplay) -> Bool { !settings.blueLight.off.contains(display.key.id) }

    func setBlueLight(_ on: Bool, for display: ManagedDisplay) {
        update {
            if on { $0.blueLight.off.remove(display.key.id) } else { $0.blueLight.off.insert(display.key.id) }
        }
    }

    // MARK: Modes

    func filter(for display: ManagedDisplay) -> ModeFilter {
        settings.filters[display.key.id] ?? .defaults(for: display.modes, builtIn: display.isBuiltIn)
    }

    func setFilter(_ filter: ModeFilter, for display: ManagedDisplay) {
        update { $0.filters[display.key.id] = filter }
    }

    func showsAll(_ display: ManagedDisplay) -> Bool { settings.showAllModes[display.key.id] ?? false }

    func setShowsAll(_ on: Bool, for display: ManagedDisplay) {
        update { $0.showAllModes[display.key.id] = on }
    }

    func modes(for display: ManagedDisplay) -> [DisplayModeInfo] {
        ModeFiltering.filtered(display.modes, by: filter(for: display), showAll: showsAll(display))
    }

    /// The refresh rates this display offers, fastest first (filter chips).
    func chipRefreshRates(for display: ManagedDisplay) -> [Int] {
        Array(Set(display.modes.map(\.refresh))).sorted(by: >)
    }

    func chipAspects(for display: ManagedDisplay) -> [ModeFilter.Aspect] {
        ModeFilter.Aspect.allCases.filter { aspect in display.modes.contains { $0.aspect == aspect } }
    }

    func chipDepths(for display: ManagedDisplay) -> [Int] {
        Array(Set(display.modes.map(\.depth))).sorted(by: >)
    }

    func switchMode(to mode: DisplayModeInfo, on display: ManagedDisplay) {
        switcher.switchMode(to: mode, on: display)
    }

    func usesNotchArea(_ display: ManagedDisplay) -> Bool { display.currentMode?.aspect == .notch }

    func setUsesNotchArea(_ on: Bool, on display: ManagedDisplay) {
        guard on != usesNotchArea(display) else { return }
        switcher.switchNotch(on: display)
    }

    func activatePreset(_ name: String, on display: ManagedDisplay) {
        presetError = presets.activate(name, on: display.id)
            ? nil : String(localized: "The display did not switch to this preset.", bundle: .module)
    }

    // MARK: Navigation (like the Mouse page)

    var canGoBack: Bool { !path.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    func navigate(to path: [String]) {
        if path.count < self.path.count { forward = Array(self.path.suffix(from: path.count)) } else { forward = [] }
        self.path = path
    }

    func goBack() { navigate(to: Array(path.dropLast())) }

    func goForward() {
        guard let next = forward.first else { return }
        let rest = Array(forward.dropFirst())
        path.append(next)
        forward = rest
    }

    func display(for key: String) -> ManagedDisplay? { manager.displays.first { $0.key.id == key } }

    /// The settings file was read again: the page, the filter, the keys and the overlay follow it.
    func refresh() {
        settings = store.settings.displays
        saveError = nil
        hooks.settingsChanged(settings)
    }

    private func update(_ change: (inout DisplaySettings) -> Void) {
        var app = store.settings
        change(&app.displays)
        do {
            try store.save(app)
            saveError = nil
        } catch {
            saveError = String(localized: "Could not save the settings: \(error.localizedDescription)", bundle: .module)
        }
        settings = store.settings.displays
        hooks.settingsChanged(settings)
    }
}
