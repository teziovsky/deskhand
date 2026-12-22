import AppKit
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite struct ShelfPruneTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("ShelfPruneTests-\(UUID().uuidString)", isDirectory: true)
    private var store: ShelfStore { ShelfStore(directory: root) }

    private func makeModel() -> ShelfModel {
        ShelfModel(store: store, importer: DropImporter(itemsDirectory: store.itemsDirectory))
    }

    private func itemFile(_ name: String) throws -> URL {
        try FileManager.default.createDirectory(at: store.itemsDirectory, withIntermediateDirectories: true)
        let url = store.itemsDirectory.appendingPathComponent(name)
        try Data("kept".utf8).write(to: url)
        return url
    }

    @Test func itemsFileReAddedAsPlainFileSurvivesRelaunch() throws {
        let url = try itemFile("note.txt")
        makeModel().add(urls: [url])  // re-added from Finder: appOwned is false
        _ = makeModel()
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func damagedShelfFileKeepsShelfItems() throws {
        let url = try itemFile("note.txt")
        try Data("{".utf8).write(to: store.fileURL)
        let model = makeModel()
        #expect(model.loadOutcome != .loaded)
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func unreadableShelfFileIsMovedAsideNotOverwritten() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(#"{"contents":{"entries":[]},"floatingFrames":{}}"#.utf8).write(to: store.fileURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: store.fileURL.path)
        let (_, outcome) = store.load()
        guard case .corrupt(let backup?) = outcome else {
            Issue.record("expected the unreadable file to be moved aside, got \(outcome)")
            return
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: backup.path)
    }

    @Test func settingsPageReportsDamagedShelfFile() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: store.fileURL)
        let settings = SettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        let hooks = ShelfSettingsModel.Hooks(applyShortcut: { _ in true }, showShelf: {})
        let page = ShelfSettingsModel(store: settings, shelf: makeModel(), hooks: hooks)
        #expect(page.loadNotice?.contains("shelf.json.broken-") == true)
    }
}
