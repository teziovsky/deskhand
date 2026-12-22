import XCTest
@testable import DeskhandCore

final class SettingsStoreTests: XCTestCase {
    private var dir: URL!
    private var fileURL: URL { dir.appendingPathComponent("settings.json") }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("tmb-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testMissingFileYieldsDefaults() {
        let store = SettingsStore(fileURL: fileURL)
        XCTAssertEqual(store.load(), .missingFile)
        XCTAssertEqual(store.settings, AppSettings.defaults)
    }

    func testValidFileReportsLoaded() throws {
        try SettingsStore(fileURL: fileURL).save(AppSettings.defaults)
        XCTAssertEqual(SettingsStore(fileURL: fileURL).load(), .loaded)
    }

    func testCorruptFileReportsBackupURL() throws {
        try Data("{not json".utf8).write(to: fileURL)
        let store = SettingsStore(fileURL: fileURL)
        guard case .corrupt(let backup) = store.load() else { return XCTFail("expected .corrupt") }
        let backupURL = try XCTUnwrap(backup)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
        XCTAssertTrue(backupURL.lastPathComponent.hasPrefix("settings.json.broken-"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testCorruptFileKeepsCurrentSettingsWhenAsked() throws {
        let store = SettingsStore(fileURL: fileURL)
        var current = AppSettings.defaults
        current.general.language = .polish
        current.mouse.profiles.removeLast()
        try store.save(current)
        try Data("{not json".utf8).write(to: fileURL)

        guard case .corrupt = store.load(onCorrupt: .keepCurrent) else { return XCTFail("expected .corrupt") }
        XCTAssertEqual(store.settings, current)
    }

    func testRoundTripIsLossless() throws {
        let nested = dir.appendingPathComponent("sub/settings.json")
        let store = SettingsStore(fileURL: nested)
        try store.save(AppSettings.defaults)
        let reloaded = SettingsStore(fileURL: nested)
        reloaded.load()
        XCTAssertEqual(reloaded.settings, AppSettings.defaults)
    }

    func testMissingKeysUseDefaults() throws {
        try Data(#"{"general":{"language":"polish"}}"#.utf8).write(to: fileURL)
        let store = SettingsStore(fileURL: fileURL)
        store.load()
        XCTAssertEqual(store.settings.general.language, .polish)
        XCTAssertTrue(store.settings.general.launchAtLogin)
        XCTAssertEqual(store.settings.mouse, MouseSettings.defaults)
    }

    func testCorruptFileIsBackedUpAndDefaultsUsed() throws {
        let original = Data("{not json".utf8)
        try original.write(to: fileURL)
        let store = SettingsStore(fileURL: fileURL)
        store.load()
        XCTAssertEqual(store.settings, AppSettings.defaults)
        let backups = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix("settings.json.broken-") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(backups[0])), original)
    }

    func testOutOfRangeValuesAreClamped() throws {
        let json = """
        {"mouse":{"profiles":[
          {"id":"00000000-0000-0000-0000-000000000001","name":"A",
           "match":{"category":"mouse"},
           "pointer":{"speed":1.7},
           "scroll":{"speed":{"vertical":-5,"horizontal":500},
                     "modifiers":{"option":{"changeSpeed":{"multiplier":0}},
                                  "shift":{"changeSpeed":{"multiplier":-3}},
                                  "control":{"changeSpeed":{"multiplier":50}},
                                  "command":"scrollHorizontally"}}}
        ]}}
        """
        try Data(json.utf8).write(to: fileURL)
        let store = SettingsStore(fileURL: fileURL)
        store.load()
        let profile = try XCTUnwrap(store.settings.mouse.profiles.first)
        XCTAssertEqual(profile.pointer.speed, 1)
        XCTAssertEqual(profile.scroll.speed.vertical, 0)
        XCTAssertEqual(profile.scroll.speed.horizontal, 200)
        XCTAssertEqual(profile.scroll.modifiers[.option], .changeSpeed(multiplier: 0.1))
        XCTAssertEqual(profile.scroll.modifiers[.shift], .changeSpeed(multiplier: 0.1))
        XCTAssertEqual(profile.scroll.modifiers[.control], .changeSpeed(multiplier: 10))
        XCTAssertEqual(profile.scroll.modifiers[.command], .scrollHorizontally)
    }

    func testSaveIsPrettyPrintedWithSortedKeys() throws {
        let store = SettingsStore(fileURL: fileURL)
        var settings = AppSettings(mouse: SampleMouse.settings)
        settings.mouse.profiles[0].scroll.modifiers[.shift] = .scrollHorizontally
        try store.save(settings)
        let text = try String(contentsOf: fileURL, encoding: .utf8)
        XCTAssertTrue(text.contains("\"general\" : {"))
        let general = try XCTUnwrap(text.range(of: "\"general\""))
        let mouse = try XCTUnwrap(text.range(of: "\"mouse\""))
        XCTAssertLessThan(general.lowerBound, mouse.lowerBound)
        XCTAssertTrue(text.contains("\"option\" : {"))
        XCTAssertTrue(text.contains("\"changeSpeed\""))
        XCTAssertTrue(text.contains("\"scrollHorizontally\""))
    }

    func testSaveUpdatesInMemorySettings() throws {
        let store = SettingsStore(fileURL: fileURL)
        var changed = AppSettings.defaults
        changed.general.language = .english
        try store.save(changed)
        XCTAssertEqual(store.settings.general.language, .english)
    }

    func testDefaultURLIsInApplicationSupport() {
        XCTAssertTrue(SettingsStore.defaultURL.path.hasSuffix("Application Support/Deskhand/settings.json"))
    }

    func testRelocateWritesTheCurrentSettingsToTheNewFile() throws {
        let store = SettingsStore(fileURL: fileURL)
        var current = AppSettings.defaults
        current.general.language = .polish
        try store.save(current)
        let other = dir.appendingPathComponent("iCloud/settings.json")
        store.relocate(to: other)
        XCTAssertEqual(store.fileURL, other)
        XCTAssertEqual(store.settings.general.language, .polish, "relocating alone keeps the settings in memory")
        try store.save(store.settings)
        let reread = SettingsStore(fileURL: other)
        XCTAssertEqual(reread.load(), .loaded)
        XCTAssertEqual(reread.settings.general.language, .polish)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), "the old file stays as a backup")
    }
}
