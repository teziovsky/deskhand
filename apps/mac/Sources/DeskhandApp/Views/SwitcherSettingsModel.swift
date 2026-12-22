import Foundation
import Observation
import DeskhandCore

/// The Window Switcher pages: shortcuts, app rules and behaviour. Every change is saved and re-registers the
/// shortcuts at once.
@Observable
final class SwitcherSettingsModel {
    struct Hooks {
        /// Applies the settings to the running module; false when a shortcut could not be registered.
        var apply: (SwitcherSettings) -> Bool
        /// A shortcut recorder started (true) or stopped: the switcher lets go of ⌘⇥ meanwhile.
        var setRecording: (Bool) -> Void
        var requestScreenRecording: () -> Void
        /// Mouse profiles changed too (a deleted shortcut a swipe opened).
        var mouseChanged: () -> Void
    }

    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let hooks: Hooks
    private(set) var settings: SwitcherSettings
    private(set) var saveError: String?
    private(set) var registrationError: String?
    /// Pushed shortcut pages.
    private(set) var path: [UUID] = []

    init(store: SettingsStore, hooks: Hooks) {
        self.store = store
        self.hooks = hooks
        settings = store.settings.switcher
    }

    func refresh() {
        settings = store.settings.switcher
        path = path.filter { id in settings.shortcuts.contains { $0.id == id } }
    }

    func navigate(to newPath: [UUID]) { path = newPath }

    func goBack() {
        if !path.isEmpty { path.removeLast() }
    }

    // MARK: Shortcuts

    func update(_ shortcut: SwitcherShortcut) {
        change { settings in
            if let index = settings.shortcuts.firstIndex(where: { $0.id == shortcut.id }) {
                settings.shortcuts[index] = shortcut
            }
        }
    }

    /// A copy of "Visible desktops" without a shortcut, opened for editing.
    @discardableResult
    func addShortcut() -> UUID {
        var shortcut = SwitcherShortcut.defaults[0]
        shortcut.id = UUID()
        shortcut.name = String(localized: "New shortcut", bundle: .module)
        shortcut.combo = nil
        change { $0.shortcuts.append(shortcut) }
        return shortcut.id
    }

    /// Removes the shortcut; swipes that opened it go back to macOS.
    func delete(_ id: UUID) {
        var app = store.settings
        app.switcher.shortcuts.removeAll { $0.id == id }
        var mouseChanged = false
        for index in app.mouse.profiles.indices {
            for (gesture, action) in app.mouse.profiles[index].gestures where action == .switcher(shortcutID: id) {
                app.mouse.profiles[index].gestures[gesture] = .system
                mouseChanged = true
            }
        }
        path.removeAll { $0 == id }
        save(app)
        if mouseChanged { hooks.mouseChanged() }
    }

    /// Who else uses this combination: another switcher shortcut or the shelf's.
    func conflict(for combo: KeyCombo, excluding id: UUID) -> String? {
        if let other = settings.shortcuts.first(where: {
            $0.id != id && ($0.combo == combo || (!$0.exceptionApps.isEmpty && $0.exceptionCombo == combo))
        }) {
            return String(localized: "Already used by “\(other.name)”.", bundle: .module)
        }
        if store.settings.shelf.showHideShortcut == combo {
            return String(localized: "Already used to show the shelf.", bundle: .module)
        }
        return nil
    }

    // MARK: Exception apps

    /// Apps picked in the open panel keep this shortcut for themselves; the first one also suggests the
    /// shortcut the switcher uses in them (the same one with ⌥, e.g. ⌘⌥`).
    func addExceptionApps(_ urls: [URL], to id: UUID) {
        guard var shortcut = settings.shortcuts.first(where: { $0.id == id }) else { return }
        for url in urls {
            guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier,
                  !shortcut.exceptionApps.contains(where: { $0.bundleID == bundleID }) else { continue }
            let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            shortcut.exceptionApps.append(ExceptionApp(bundleID: bundleID, name: name))
        }
        if shortcut.exceptionCombo == nil, let suggested = shortcut.suggestedExceptionCombo,
           conflict(for: suggested, excluding: id) == nil {
            shortcut.exceptionCombo = suggested
        }
        update(shortcut)
    }

    func removeExceptionApp(_ bundleID: String, from id: UUID) {
        guard var shortcut = settings.shortcuts.first(where: { $0.id == id }) else { return }
        shortcut.exceptionApps.removeAll { $0.bundleID == bundleID }
        update(shortcut)
    }

    /// Nil when it was set; else who uses the combination already.
    @discardableResult
    func setExceptionCombo(_ combo: KeyCombo?, for id: UUID) -> String? {
        guard var shortcut = settings.shortcuts.first(where: { $0.id == id }) else { return nil }
        if let combo {
            if combo == shortcut.combo {
                return String(localized: "Pick a different shortcut: this one goes to the apps above.", bundle: .module)
            }
            if let message = conflict(for: combo, excluding: id) { return message }
        }
        shortcut.exceptionCombo = combo
        update(shortcut)
        return nil
    }

    func setRecording(_ recording: Bool) {
        hooks.setRecording(recording)
    }

    // MARK: Apps and behaviour

    func setRule(_ rule: AppRule) {
        change { settings in
            if let index = settings.appRules.firstIndex(where: { $0.bundleID == rule.bundleID }) {
                settings.appRules[index] = rule
            } else {
                settings.appRules.append(rule)
            }
        }
    }

    func removeRule(bundleID: String) {
        change { $0.appRules.removeAll { $0.bundleID == bundleID } }
    }

    /// An app picked in the open panel; new rules start as "always hide".
    func addApp(url: URL) {
        guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier,
              !settings.appRules.contains(where: { $0.bundleID == bundleID }) else { return }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        setRule(AppRule(bundleID: bundleID, name: name, mode: .alwaysHide))
    }

    func setShowWindowlessApps(_ on: Bool) { change { $0.showWindowlessApps = on } }
    func setQuickSwitch(_ on: Bool) { change { $0.quickSwitch = on } }
    func setShowOn(_ showOn: SwitcherSettings.ShowOn) { change { $0.showOn = showOn } }

    /// Empty means the default `aerospace focus --window-id {id}`.
    func setFocusCommand(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        change { $0.aerospaceFocusCommand = trimmed.isEmpty ? nil : command }
    }

    func requestScreenRecording() {
        hooks.requestScreenRecording()
    }

    // MARK: Saving

    private func change(_ edit: (inout SwitcherSettings) -> Void) {
        var app = store.settings
        edit(&app.switcher)
        guard app.switcher != store.settings.switcher else { return }
        save(app)
    }

    private func save(_ app: AppSettings) {
        do {
            try store.save(app)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
            return
        }
        settings = store.settings.switcher
        registrationError = hooks.apply(settings)
            ? nil
            : String(
                localized: "Some shortcuts could not be registered: macOS or another app uses them.", bundle: .module)
    }
}

extension SwitcherSettingsModel {
    /// The page wired to the running module and the Mouse page (swipes can open a switcher shortcut).
    static func live(
        store: SettingsStore, switcher: SwitcherModule, box: MouseSettingsBox, mouse: MouseController
    ) -> SwitcherSettingsModel {
        mouse.switcherShortcuts = {
            guard store.settings.switcher.enabled else { return [] }
            return store.settings.switcher.shortcuts.map { SwitcherShortcutChoice(id: $0.id, name: $0.name) }
        }
        return SwitcherSettingsModel(store: store, hooks: .init(
            apply: { [weak switcher] settings in
                guard let switcher, switcher.isRunning else { return true }
                return switcher.controller.applySettings(settings)
            },
            setRecording: { [weak switcher] recording in
                guard let switcher else { return }
                if recording {
                    switcher.controller.beginRecording()
                } else {
                    switcher.controller.endRecording(resume: switcher.isRunning)
                }
            },
            requestScreenRecording: { [weak switcher] in switcher?.screenRecording.request() },
            mouseChanged: { [weak mouse] in
                box.set(store.settings.mouse)
                mouse?.refresh()
            }))
    }
}
