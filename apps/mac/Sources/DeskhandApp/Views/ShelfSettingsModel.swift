import AppKit
import Observation
import DeskhandCore

/// The Shelf settings page: placement, drag behaviour, ignored apps, the show/hide shortcut and the contents.
@Observable final class ShelfSettingsModel {
    struct Hooks {
        /// Registers the shortcut (nil removes it). False when it cannot be registered; the old one then stays.
        var applyShortcut: (KeyCombo?) -> Bool
        var showShelf: () -> Void
        /// The presenter follows mode, edge, animation, drag and ignored-app changes.
        var settingsChanged: (ShelfSettings) -> Void = { _ in }
        /// Plays a floating animation (the Preview button).
        var preview: (FloatingAnimation) -> Void = { _ in }
    }

    let shelf: ShelfModel
    private(set) var shortcut: KeyCombo?
    private(set) var shortcutError: String?
    private(set) var saveError: String?
    /// Mode, edge, drag appearance, animation and ignored apps as saved.
    private(set) var placement: ShelfSettings
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let hooks: Hooks

    init(store: SettingsStore, shelf: ShelfModel, hooks: Hooks) {
        self.store = store
        self.shelf = shelf
        self.hooks = hooks
        shortcut = store.settings.shelf.showHideShortcut
        placement = store.settings.shelf
    }

    // MARK: Placement

    /// Switching mode keeps the drag choice only when it exists in the new mode.
    func setMode(_ mode: ShelfMode) {
        update {
            $0.mode = mode
            $0.appearWhileDragging = $0.appearWhileDragging.valid(for: mode)
        }
    }

    func setEdge(_ edge: ShelfEdge) { update { $0.edge = edge } }

    /// The floating shelf was dragged to a screen edge: it lives there now.
    func dock(at edge: ShelfEdge) {
        update {
            $0.mode = .edge
            $0.edge = edge
            $0.appearWhileDragging = $0.appearWhileDragging.valid(for: .edge)
        }
    }

    /// A docked shelf was pulled away from its edge: it floats again.
    func undock() { setMode(.floating) }

    func setAppearance(_ appearance: DragAppearance) {
        update { $0.appearWhileDragging = appearance.valid(for: $0.mode) }
    }

    func setAnimation(_ animation: FloatingAnimation) { update { $0.floatingAnimation = animation } }

    func setItemStyle(_ style: ShelfItemStyle) { update { $0.itemStyle = style } }

    /// One of the switchable behaviours.
    func set<Value>(_ setting: WritableKeyPath<ShelfSettings, Value>, _ value: Value) {
        update { $0[keyPath: setting] = value }
    }

    func setFloatingPosition(_ position: FloatingPosition) { update { $0.floatingPosition = position } }

    func previewAnimation() { hooks.preview(placement.floatingAnimation) }

    /// Adds an app by its bundle (from the "+" open panel); its bundle ID decides, so a duplicate is skipped.
    func addIgnoredApp(at url: URL) {
        guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier,
              !placement.ignoredApps.contains(where: { $0.bundleID == bundleID }) else { return }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        update { $0.ignoredApps.append(IgnoredApp(bundleID: bundleID, name: name)) }
    }

    func removeIgnoredApps(_ bundleIDs: Set<String>) {
        guard placement.ignoredApps.contains(where: { bundleIDs.contains($0.bundleID) }) else { return }
        update { $0.ignoredApps.removeAll { bundleIDs.contains($0.bundleID) } }
    }

    /// Saves on top of the current file (other pages' settings stay) and tells the presenter.
    private func update(_ change: (inout ShelfSettings) -> Void) {
        var settings = store.settings
        change(&settings.shelf)
        do {
            try store.save(settings)
            saveError = nil
        } catch {
            saveError = String(localized: "Could not save settings: \(error.localizedDescription)", bundle: .module)
        }
        placement = store.settings.shelf
        hooks.settingsChanged(placement)
    }

    /// Shown while the shelf started empty because shelf.json was damaged.
    var loadNotice: String? {
        guard case .corrupt(let backup) = shelf.loadOutcome else { return nil }
        guard let backup else {
            return String(localized: "The shelf file was damaged, so the shelf started empty.", bundle: .module)
        }
        return String(
            localized: "The shelf file was damaged, so the shelf started empty. It was kept as \(backup.path).",
            bundle: .module)
    }

    var canRemoveMissing: Bool { !shelf.missing.isEmpty }
    /// "Clear Shelf" only removes unlocked items.
    var canClear: Bool { shelf.contents.entries.contains { !$0.locked } }

    /// Registers first and saves only what works: a combination that cannot be registered leaves the
    /// previous shortcut in place.
    func setShortcut(_ combo: KeyCombo?) {
        guard hooks.applyShortcut(combo) else {
            shortcutError = String(localized: "This shortcut is used by another app or by macOS.", bundle: .module)
            return
        }
        shortcutError = nil
        var settings = store.settings
        settings.shelf.showHideShortcut = combo
        do {
            try store.save(settings)
            saveError = nil
        } catch {
            saveError = String(localized: "Could not save settings: \(error.localizedDescription)", bundle: .module)
        }
        shortcut = store.settings.shelf.showHideShortcut
    }

    /// After the settings file was reloaded by hand.
    func refresh() {
        shortcut = store.settings.shelf.showHideShortcut
        placement = store.settings.shelf
    }

    func showShelf() { hooks.showShelf() }

    func openKeyboardShortcuts() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func revealShelfFile() {
        let url = ShelfStore.defaultDirectory.appendingPathComponent("shelf.json")
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(ShelfStore.defaultDirectory)
        }
    }
}
