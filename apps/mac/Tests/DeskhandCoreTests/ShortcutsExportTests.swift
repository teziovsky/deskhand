import XCTest
@testable import DeskhandCore

final class ShortcutsExportTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("tmb-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testDefaultSwitcherShortcutsAreExportedWithKeyCodesAndDisplay() {
        let export = ShortcutsExport(settings: AppSettings())
        XCTAssertEqual(export.version, 1)
        XCTAssertEqual(export.switcher.map(\.name), ["Visible desktops", "All desktops", "Active app"])
        let first = export.switcher[0]
        XCTAssertEqual(first.combo, ShortcutsExport.Combo(keyCode: 48, modifiers: KeyCombo.command, display: "⌘⇥"))
        XCTAssertEqual(first.desktops, "visible")
        XCTAssertEqual(export.switcher[1].desktops, "all")
        XCTAssertEqual(export.switcher[2].apps, "activeApp")
        XCTAssertTrue(export.modules.switcher)
    }

    func testExceptionComboAndAppsAreExported() {
        var settings = AppSettings.defaults
        settings.switcher.shortcuts[2].exceptionApps = [ExceptionApp(bundleID: "com.mitchellh.ghostty", name: "Ghostty")]
        settings.switcher.shortcuts[2].exceptionCombo = KeyCombo(keyCode: 50, modifiers: KeyCombo.command | KeyCombo.option)
        let app = ShortcutsExport(settings: settings).switcher[2]
        XCTAssertEqual(app.exceptionApps, ["Ghostty"])
        XCTAssertEqual(app.exceptionCombo?.display, "⌥⌘`")
    }

    func testShelfLayoutsAndBrightnessKeys() {
        var settings = AppSettings.defaults
        settings.shelf.showHideShortcut = KeyCombo(keyCode: 16, modifiers: KeyCombo.command | KeyCombo.shift)
        settings.layouts.layouts = [WindowLayout(name: "Desk", combo: KeyCombo(keyCode: 29, modifiers: 0x1B00)),
                                    WindowLayout(name: "No key")]
        settings.displays.brightnessKeys = false
        let export = ShortcutsExport(settings: settings)
        XCTAssertEqual(export.shelfShowHide?.keyCode, 16)
        XCTAssertEqual(export.layouts.map(\.name), ["Desk", "No key"])
        XCTAssertEqual(export.layouts[0].combo?.modifiers, 0x1B00)
        XCTAssertNil(export.layouts[1].combo)
        XCTAssertFalse(export.brightnessKeys)
    }

    func testGesturesResolveSwitcherNamesAndKeepProfileName() throws {
        var settings = AppSettings(mouse: SampleMouse.settings)
        let index = try XCTUnwrap(settings.mouse.profiles.firstIndex { $0.match.category == .trackpad })
        settings.mouse.profiles[index].gestures = [
            SwipeGesture(fingers: 3, direction: .left): .shell(command: "workspace.sh next"),
            SwipeGesture(fingers: 4, direction: .up): .switcher(shortcutID: SwitcherShortcut.defaults[1].id),
            SwipeGesture(fingers: 3, direction: .down): .shortcut(KeyCombo(keyCode: 49, modifiers: KeyCombo.control)),
            SwipeGesture(fingers: 4, direction: .down): .system,
        ]
        let gestures = ShortcutsExport(settings: settings).gestures
        // stable order: profile, then the settings page order (3-left, 3-right, 3-up, 3-down, 4-...)
        XCTAssertEqual(gestures.map(\.gesture), ["3-left", "3-down", "4-up"])
        XCTAssertEqual(gestures[0].profile, settings.mouse.profiles[index].name)
        XCTAssertEqual(gestures[0].kind, "shell")
        XCTAssertEqual(gestures[0].command, "workspace.sh next")
        XCTAssertEqual(gestures[1].kind, "shortcut")
        XCTAssertEqual(gestures[1].combo?.display, "⌃Space")
        XCTAssertEqual(gestures[2].kind, "switcher")
        XCTAssertEqual(gestures[2].switcher, "All desktops")
    }

    func testStoreWritesExportOnSaveAndLoadOnlyWhenAsked() throws {
        let settingsURL = dir.appendingPathComponent("settings.json")
        let exportURL = dir.appendingPathComponent("shortcuts.json")

        try SettingsStore(fileURL: settingsURL).save(.defaults)
        XCTAssertFalse(FileManager.default.fileExists(atPath: exportURL.path))

        let store = SettingsStore(fileURL: settingsURL, exportURL: exportURL)
        store.load()
        let loaded = try JSONDecoder().decode(ShortcutsExport.self, from: Data(contentsOf: exportURL))
        XCTAssertEqual(loaded, ShortcutsExport(settings: .defaults))

        var changed = AppSettings.defaults
        changed.shelf.showHideShortcut = KeyCombo(keyCode: 4, modifiers: KeyCombo.command)
        try store.save(changed)
        let saved = try JSONDecoder().decode(ShortcutsExport.self, from: Data(contentsOf: exportURL))
        XCTAssertEqual(saved.shelfShowHide?.display, "⌘H")
    }

    func testUnchangedExportIsNotRewritten() throws {
        let exportURL = dir.appendingPathComponent("shortcuts.json")
        let store = SettingsStore(fileURL: dir.appendingPathComponent("settings.json"), exportURL: exportURL)
        try store.save(.defaults)
        let before = try FileManager.default.attributesOfItem(atPath: exportURL.path)[.modificationDate] as? Date
        Thread.sleep(forTimeInterval: 0.05)
        var other = AppSettings.defaults
        other.shelf.mode = .edge // not a shortcut: the export stays byte-identical
        try store.save(other)
        let after = try FileManager.default.attributesOfItem(atPath: exportURL.path)[.modificationDate] as? Date
        XCTAssertEqual(before, after)
    }
}
