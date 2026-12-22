import XCTest
import DeskhandCore
@testable import DeskhandApp

@MainActor
final class GeneralSettingsModelTests: XCTestCase {
    private var dir: URL!
    private var fileURL: URL { dir.appendingPathComponent("settings.json") }
    private var store: SettingsStore!
    private var box: MouseSettingsBox!
    private var events: [String] = []
    private var current = AppSettings(mouse: SampleMouse.settings)

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("general-model-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        current.general.language = .english
        current.mouse.profiles.removeLast()
        store = SettingsStore(fileURL: fileURL)
        try store.save(current)
        box = MouseSettingsBox(store.settings.mouse)
        events = []
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeModel(
        launchOutcome: LoadOutcome = .loaded, relauncherStarts: Bool = true,
        accessibility: Bool = false, tapStatus: ScrollTapStatus = ScrollTapStatus()
    ) -> GeneralSettingsModel {
        GeneralSettingsModel(
            store: store, mouseBox: box,
            permissions: Permissions(isTrusted: { accessibility }, requestTrust: { accessibility }),
            tapStatus: tapStatus,
            launchOutcome: launchOutcome,
            hooks: .init(
                reapplyDevices: { [unowned self] in events.append("reapply") },
                prepareForRelaunch: { [unowned self] in events.append("prepare") },
                launchRelauncher: { [unowned self] in events.append("relauncher"); return relauncherStarts },
                terminate: { [unowned self] in events.append("terminate") },
                isLaunchAtLoginEnabled: { true },
                applyLanguage: { [unowned self] in events.append("language \($0)") },
                grantAccessibility: { [unowned self] in events.append("grant") }))
    }

    func testReloadOfCorruptFileKeepsCurrentSettingsAndPushesNothing() throws {
        let model = makeModel()
        try Data("{broken".utf8).write(to: fileURL)

        model.reload()

        XCTAssertEqual(store.settings, current)
        XCTAssertEqual(box.get(), current.mouse)
        XCTAssertEqual(events, [], "no device re-apply and no language change")
        let error = try XCTUnwrap(model.reloadError)
        let backups = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains(".broken-") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertTrue(error.contains(backups[0]), "the message names the backup: \(error)")
        // The kept settings are written back, so the next launch does not fall back to defaults.
        let reloaded = SettingsStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.load(), .loaded)
        XCTAssertEqual(reloaded.settings, current)
    }

    func testReloadOfMissingFileKeepsCurrentSettingsAndWritesThemAgain() throws {
        let model = makeModel()
        try FileManager.default.removeItem(at: fileURL)

        model.reload()

        XCTAssertEqual(store.settings, current)
        XCTAssertEqual(events, [], "no device re-apply and no language change")
        XCTAssertNotNil(model.reloadError)
        let reloaded = SettingsStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.load(), .loaded)
        XCTAssertEqual(reloaded.settings, current)
    }

    /// A folder where the file should be: there, but not readable (as an iCloud file that cannot download).
    func testReloadOfUnreadableFileKeepsCurrentSettingsAndTouchesNothing() throws {
        let model = makeModel()
        try FileManager.default.removeItem(at: fileURL)
        try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)

        model.reload()

        XCTAssertEqual(store.settings, current)
        XCTAssertEqual(events, [])
        XCTAssertNotNil(model.reloadError)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue, "the unreadable file was not replaced")
    }

    func testReloadOfFileWithInvalidValuesAppliesTheRestAndSaysWhich() throws {
        let model = makeModel()
        try Data(#"{"shelf": {"mode": "hovering", "enabled": false}}"#.utf8).write(to: fileURL)

        model.reload()

        XCTAssertFalse(store.settings.shelf.enabled)
        XCTAssertTrue(events.contains("reapply"))
        let notice = try XCTUnwrap(model.reloadError)
        XCTAssertTrue(notice.contains("shelf.mode"), notice)
    }

    func testLaunchNoticesForUnreadableAndRepairedFiles() {
        XCTAssertNotNil(makeModel(launchOutcome: .unreadable).launchNotice)
        let repaired = makeModel(launchOutcome: .repaired(backupURL: nil, invalid: ["a", "b", "c", "d", "e"]))
        XCTAssertEqual(repaired.launchNotice?.contains("a, b, c, d, …"), true)
    }

    func testReloadOfValidFilePushesItAndClearsError() throws {
        let model = makeModel()
        try Data("{broken".utf8).write(to: fileURL)
        model.reload()
        var edited = current
        edited.mouse.profiles.removeFirst()
        try SettingsStore(fileURL: fileURL).save(edited)

        model.reload()

        XCTAssertNil(model.reloadError)
        XCTAssertEqual(box.get(), edited.mouse)
        XCTAssertEqual(events, ["reapply", "language english"])
    }

    func testCorruptLaunchShowsOneTimeNotice() {
        let backup = dir.appendingPathComponent("settings.json.broken-x")
        let model = makeModel(launchOutcome: .corrupt(backupURL: backup))
        XCTAssertTrue(model.launchNotice?.contains(backup.path) == true)
        model.dismissLaunchNotice()
        XCTAssertNil(model.launchNotice)
        XCTAssertNil(makeModel(launchOutcome: .missingFile).launchNotice)
    }

    func testRestartRestoresDevicesBeforeQuitting() {
        makeModel().restart()
        XCTAssertEqual(events, ["relauncher", "prepare", "terminate"])
    }

    func testRestartDoesNothingWhenRelauncherCannotStart() {
        makeModel(relauncherStarts: false).restart()
        XCTAssertEqual(events, ["relauncher"])
    }

    func testSaveFailureIsSurfaced() throws {
        let model = makeModel()
        try FileManager.default.removeItem(at: fileURL)
        try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)
        model.setLanguage(.polish)
        XCTAssertNotNil(model.saveError)
    }

    func testStatusActiveWhenGrantedAndTapRunning() {
        let status = ScrollTapStatus()
        status.attemptStart(accessibilityGranted: true) { true }
        XCTAssertEqual(makeModel(accessibility: true, tapStatus: status).accessibilityStatus, .active)
    }

    func testStatusNotRunningWhenGrantedButTapFailed() {
        let status = ScrollTapStatus()
        status.attemptStart(accessibilityGranted: true) { false }
        XCTAssertEqual(makeModel(accessibility: true, tapStatus: status).accessibilityStatus, .allowedButNotRunning)
    }

    func testStatusNotAllowedWithoutPermission() {
        XCTAssertEqual(makeModel(accessibility: false).accessibilityStatus, .notAllowed)
    }

    func testGrantAccessibilityCallsHook() {
        makeModel().grantAccessibility()
        XCTAssertEqual(events, ["grant"])
    }

    func testSystemLanguageLabelNamesTheSystemLanguage() {
        let label = GeneralSettingsModel.systemLanguageName(
            preferredLanguages: ["pl-PL", "en-US"], displayLocale: Locale(identifier: "pl"))
        XCTAssertEqual(label, "Polski")
        XCTAssertNil(GeneralSettingsModel.systemLanguageName(preferredLanguages: [],
            displayLocale: Locale(identifier: "en")))
    }
}
