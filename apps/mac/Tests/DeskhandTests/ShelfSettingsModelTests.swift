import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class ShelfSettingsModelTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("ShelfSettingsModelTests-\(UUID().uuidString)", isDirectory: true)
    private var applied = 0
    private var registrationWorks = true

    private lazy var store: SettingsStore = {
        let store = SettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        var settings = AppSettings()
        settings.shelf.ignoredApps = ["One", "Two", "Three"].map { IgnoredApp(bundleID: "com.example.\($0)", name: $0) }
        try? store.save(settings)
        return store
    }()

    private lazy var shelf: ShelfModel = {
        let shelfStore = ShelfStore(directory: root.appendingPathComponent("shelf"))
        return ShelfModel(store: shelfStore, importer: DropImporter(itemsDirectory: shelfStore.itemsDirectory))
    }()

    private func makeModel() -> ShelfSettingsModel {
        ShelfSettingsModel(store: store, shelf: shelf, hooks: .init(
            applyShortcut: { [unowned self] _ in
                applied += 1
                return registrationWorks
            },
            showShelf: {},
            settingsChanged: { [unowned self] in changes.append($0) }))
    }

    private var changes: [ShelfSettings] = []

    private func makeApp(bundleID: String, name: String) throws -> URL {
        let app = root.appendingPathComponent("\(name).app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let plist: [String: String] = ["CFBundleIdentifier": bundleID, "CFBundleName": name]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Info.plist"))
        return app.deletingLastPathComponent()
    }

    @Test func switchingModeFixesAnInvalidAppearance() {
        let model = makeModel()
        model.setMode(.edge)
        model.setAppearance(.nearEdge)
        model.setMode(.floating)
        #expect(model.placement.mode == .floating)
        #expect(model.placement.appearWhileDragging == .dragStart)
        #expect(store.settings.shelf.appearWhileDragging == .dragStart)
    }

    /// Dragging the shelf to an edge docks it there in one change; pulling it away undocks.
    @Test func dockingAndUndockingAreOneChangeEach() {
        let model = makeModel()
        model.dock(at: .bottom)
        #expect(changes.count == 1)
        #expect(changes.last?.mode == .edge)
        #expect(changes.last?.edge == .bottom)
        model.undock()
        #expect(changes.count == 2)
        #expect(store.settings.shelf.mode == .floating)
        #expect(store.settings.shelf.appearWhileDragging.valid(for: .floating)
            == store.settings.shelf.appearWhileDragging)
    }

    @Test func settingsChangesReachThePresenter() {
        let model = makeModel()
        model.setEdge(.left)
        model.setAnimation(.fadeRise)
        #expect(changes.map(\.edge) == [.left, .left])
        #expect(changes.last?.floatingAnimation == .fadeRise)
        #expect(store.settings.shelf.edge == .left)
    }

    @Test func addingAnAppReadsItsBundleID() throws {
        let model = makeModel()
        try model.addIgnoredApp(at: makeApp(bundleID: "com.example.notes", name: "Notes Pro"))
        #expect(model.placement.ignoredApps.last == IgnoredApp(bundleID: "com.example.notes", name: "Notes Pro"))
        #expect(store.settings.shelf.ignoredApps.count == 4)
    }

    @Test func duplicateAppIsNotAddedTwice() throws {
        let model = makeModel()
        let app = try makeApp(bundleID: "com.example.notes", name: "Notes Pro")
        model.addIgnoredApp(at: app)
        model.addIgnoredApp(at: app)
        #expect(model.placement.ignoredApps.filter { $0.bundleID == "com.example.notes" }.count == 1)
    }

    @Test func folderWithoutBundleIDIsIgnored() {
        let model = makeModel()
        model.addIgnoredApp(at: root)
        #expect(model.placement.ignoredApps.count == 3)
    }

    @Test func removingApps() {
        let model = makeModel()
        model.removeIgnoredApps(["com.example.Two"])
        #expect(model.placement.ignoredApps.map(\.name) == ["One", "Three"])
        #expect(changes.count == 1)
    }

    @Test func clearDisabledWhenEmpty() {
        let model = makeModel()
        #expect(!model.canClear)
        shelf.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        #expect(model.canClear)
    }

    @Test func clearDisabledWhenOnlyLockedItemsRemain() throws {
        let model = makeModel()
        shelf.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        shelf.toggleLock(try #require(shelf.contents.entries.first?.id))
        #expect(!model.canClear)
    }

    @Test func removeMissingDisabledWithoutMissing() throws {
        let model = makeModel()
        #expect(!model.canRemoveMissing)
        let file = root.appendingPathComponent("gone.txt")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: file)
        shelf.add(urls: [file])
        try FileManager.default.removeItem(at: file)
        shelf.refreshMissing()
        #expect(model.canRemoveMissing)
    }

    @Test func settingShortcutSavesAndReapplies() {
        let model = makeModel()
        let combo = KeyCombo(keyCode: 1, modifiers: KeyCombo.control | KeyCombo.option)
        model.setShortcut(combo)
        #expect(model.shortcut == combo)
        #expect(applied == 1)
        let reloaded = SettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        reloaded.load()
        #expect(reloaded.settings.shelf.showHideShortcut == combo)
        #expect(model.shortcutError == nil)
    }

    @Test func shortcutThatCannotBeRegisteredKeepsThePreviousOne() {
        let model = makeModel()
        let old = KeyCombo(keyCode: 1, modifiers: KeyCombo.control | KeyCombo.option)
        model.setShortcut(old)
        registrationWorks = false
        model.setShortcut(KeyCombo(keyCode: 2, modifiers: KeyCombo.command))
        #expect(model.shortcutError != nil)
        #expect(model.shortcut == old)
        #expect(store.settings.shelf.showHideShortcut == old)
    }

    @Test func savingShortcutKeepsOtherSettings() {
        var settings = store.settings
        settings.general.language = .polish
        try? store.save(settings)
        makeModel().setShortcut(KeyCombo(keyCode: 1, modifiers: KeyCombo.command))
        #expect(store.settings.general.language == .polish)
    }
}
