import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class SwitcherSettingsModelTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("SwitcherSettingsModelTests-\(UUID().uuidString)", isDirectory: true)
    private var applied: [SwitcherSettings] = []
    private var applyWorks = true
    private var recording: [Bool] = []
    private var mouseChanges = 0

    private lazy var store: SettingsStore = {
        let store = SettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        try? store.save(AppSettings(mouse: SampleMouse.settings))
        return store
    }()

    private func make() -> SwitcherSettingsModel {
        SwitcherSettingsModel(store: store, hooks: .init(
            apply: { [unowned self] in
                applied.append($0)
                return applyWorks
            },
            setRecording: { [unowned self] in recording.append($0) },
            requestScreenRecording: {},
            mouseChanged: { [unowned self] in mouseChanges += 1 }))
    }

    @Test func addShortcutCopiesVisibleDesktops() {
        let model = make()
        let id = model.addShortcut()
        let added = model.settings.shortcuts.last
        #expect(added?.id == id)
        #expect(added?.combo == nil)
        #expect(added?.desktops == .visible && added?.view == .list)
        #expect(added?.name == "New shortcut")
        #expect(store.settings.switcher.shortcuts.count == 4)
        #expect(applied.count == 1)
    }

    @Test func deleteShortcutClearsGestureReferences() throws {
        var settings = store.settings
        let left = SwipeGesture(fingers: 3, direction: .up)
        let target = SwitcherShortcut.defaults[1].id
        let index = try #require(settings.mouse.profiles.firstIndex { $0.match.category == .trackpad })
        settings.mouse.profiles[index].gestures = [left: .switcher(shortcutID: target)]
        try store.save(settings)
        let model = make()
        model.delete(target)
        #expect(!store.settings.switcher.shortcuts.contains { $0.id == target })
        #expect(store.settings.mouse.profiles[index].gestures[left] == .system)
        #expect(mouseChanges == 1)
    }

    @Test func conflictWithShelfShortcut() throws {
        var settings = store.settings
        settings.shelf.showHideShortcut = KeyCombo(keyCode: 16, modifiers: KeyCombo.command | KeyCombo.option)
        try store.save(settings)
        let model = make()
        let own = model.settings.shortcuts[0].id
        let commandOption = KeyCombo.command | KeyCombo.option
        #expect(model.conflict(for: KeyCombo(keyCode: 16, modifiers: commandOption), excluding: own) != nil)
        #expect(model.conflict(for: KeyCombo(keyCode: 48, modifiers: commandOption), excluding: own) != nil)
        #expect(model.conflict(for: KeyCombo(keyCode: 48, modifiers: KeyCombo.command), excluding: own) == nil)
    }

    @Test func registrationFailureShowsError() {
        applyWorks = false
        let model = make()
        var shortcut = model.settings.shortcuts[0]
        shortcut.name = "Renamed"
        model.update(shortcut)
        #expect(model.registrationError != nil)
        #expect(store.settings.switcher.shortcuts[0].name == "Renamed")
    }

    @Test func recordingPausesShortcuts() {
        let model = make()
        model.setRecording(true)
        model.setRecording(false)
        #expect(recording == [true, false])
    }

    @Test func addAppReadsBundleIDAndName() throws {
        let app = root.appendingPathComponent("Proton Pass.app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let plist: [String: String] = ["CFBundleIdentifier": "me.proton.pass", "CFBundleName": "Proton Pass"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Info.plist"))
        let model = make()
        model.addApp(url: app.deletingLastPathComponent())
        #expect(model.settings.appRules.last
            == AppRule(bundleID: "me.proton.pass", name: "Proton Pass", mode: .alwaysHide))
        model.removeRule(bundleID: "me.proton.pass")
        #expect(!model.settings.appRules.contains { $0.bundleID == "me.proton.pass" })
    }

    @Test func focusCommandEmptyMeansDefault() {
        let model = make()
        model.setFocusCommand("~/bin/focus-window {id}")
        #expect(store.settings.switcher.aerospaceFocusCommand == "~/bin/focus-window {id}")
        model.setFocusCommand("   ")
        #expect(store.settings.switcher.aerospaceFocusCommand == nil)
    }

    @Test func exceptionAppsSuggestOptionShortcut() throws {
        let model = make()
        let active = SwitcherShortcut.defaults[2].id
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        model.addExceptionApps([calculator, calculator], to: active)
        let shortcut = try #require(model.settings.shortcuts.first { $0.id == active })
        #expect(shortcut.exceptionApps.map(\.bundleID) == ["com.apple.calculator"])
        #expect(shortcut.exceptionCombo == KeyCombo(keyCode: 50, modifiers: KeyCombo.command | KeyCombo.option))
        #expect(store.settings.switcher.shortcuts[2].exceptionApps.count == 1)
        model.removeExceptionApp("com.apple.calculator", from: active)
        #expect(model.settings.shortcuts[2].exceptionApps.isEmpty)
    }

    @Test func exceptionShortcutRefusesTakenCombos() {
        let model = make()
        let active = SwitcherShortcut.defaults[2].id
        // ⌘⌥⇥ is "All desktops"; ⌘` is the shortcut's own.
        #expect(model.setExceptionCombo(KeyCombo(keyCode: 48, modifiers: KeyCombo.command | KeyCombo.option),
                                        for: active) != nil)
        #expect(model.setExceptionCombo(KeyCombo(keyCode: 50, modifiers: KeyCombo.command), for: active) != nil)
        #expect(model.setExceptionCombo(KeyCombo(keyCode: 50, modifiers: KeyCombo.command | KeyCombo.control),
                                        for: active) == nil)
        #expect(model.settings.shortcuts[2].exceptionCombo?.modifiers == KeyCombo.command | KeyCombo.control)
    }
}

@MainActor @Suite struct SwitcherPauseTests {
    private func make(state: @escaping () -> [Int32: Bool], set: @escaping (Int32, Bool) -> Void,
                      registered: @escaping () -> Void) -> SwitcherController {
        let symbolic = SymbolicHotKeys(backend: .init(
            setEnabled: { set($0, $1); return true }, isEnabled: { state()[$0] ?? false }),
            defaults: UserDefaults(suiteName: "SwitcherPauseTests-\(UUID().uuidString)")!)
        return SwitcherController(deps: .init(
            cachedWindows: { nil }, refreshWindows: { [] },
            context: { SwitcherContext(activeBundleID: nil, pointerScreenID: nil,
                                                        activeWindowScreenID: nil, mru: [], appActivationOrder: []) },
            focus: { _ in }, act: { _, _ in }, modifiersHeld: { 0 }, present: {}, dismiss: {}, setKeyTap: { _ in true },
            registerHotKey: { _, _ in
                registered()
                return NSObject()
            }, symbolic: symbolic))
    }

    /// Recording ⌘⇥: macOS's own switcher must stay off (it would eat the key) and ours lets go of its hot keys.
    @Test func recordingDisablesSymbolicHotKeysAndRestores() {
        var state: [Int32: Bool] = [1: true, 2: true, 27: true]
        var registered = 0
        let controller = make(state: { state }, set: { state[$0] = $1 }, registered: { registered += 1 })
        controller.applySettings(SwitcherSettings())
        let afterApply = registered
        controller.beginRecording()
        #expect(state[1] == false && state[2] == false && state[27] == false)
        controller.endRecording(resume: true)
        #expect(state[1] == false)
        #expect(registered > afterApply)
    }

    @Test func recordingWithModuleOffGivesKeysBack() {
        var state: [Int32: Bool] = [1: true, 2: true, 27: true]
        var registered = 0
        let controller = make(state: { state }, set: { state[$0] = $1 }, registered: { registered += 1 })
        controller.beginRecording()
        #expect(state[1] == false)
        controller.endRecording(resume: false)
        #expect(state[1] == true && state[2] == true && state[27] == true)
        #expect(registered == 0)
    }

    @Test func failedRegistrationGivesThatShortcutBack() {
        var state: [Int32: Bool] = [1: true, 2: true, 27: true]
        let symbolic = SymbolicHotKeys(backend: .init(
            setEnabled: { state[$0] = $1; return true }, isEnabled: { state[$0] ?? false }),
            defaults: UserDefaults(suiteName: "SwitcherPauseTests-\(UUID().uuidString)")!)
        let controller = SwitcherController(deps: .init(
            cachedWindows: { nil }, refreshWindows: { [] },
            context: { SwitcherContext(activeBundleID: nil, pointerScreenID: nil,
                                                        activeWindowScreenID: nil, mru: [], appActivationOrder: []) },
            focus: { _ in }, act: { _, _ in }, modifiersHeld: { 0 }, present: {}, dismiss: {}, setKeyTap: { _ in true },
            registerHotKey: { combo, _ in
                combo.keyCode == 48 && combo.modifiers == KeyCombo.command ? nil : NSObject()
            },
            symbolic: symbolic))
        #expect(!controller.applySettings(SwitcherSettings()))
        #expect(state[1] == true)
        #expect(state[27] == false)
    }

}
