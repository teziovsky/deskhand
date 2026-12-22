import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class SettingsLocationTests {
    private let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("SettingsLocationTests-\(UUID().uuidString)", isDirectory: true)
    private let suite = "SettingsLocationTests-\(UUID().uuidString)"
    private var events: [String] = []
    private var choice: ExistingSettingsChoice?
    private var asked: [URL] = []
    private var confirmEmpty = true

    private var defaultFile: URL { dir.appendingPathComponent("Application Support/settings.json") }
    private lazy var location: SettingsLocation = {
        var location = SettingsLocation(defaults: UserDefaults(suiteName: suite)!)
        location.defaultFile = defaultFile
        return location
    }()

    private lazy var store: SettingsStore = {
        let store = SettingsStore(fileURL: defaultFile)
        var settings = AppSettings.defaults
        settings.general.language = .polish
        try? store.save(settings)
        return store
    }()

    deinit {
        try? FileManager.default.removeItem(at: dir)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func makeModel(
        unavailableFolder: URL? = nil, launchOutcome: LoadOutcome = .loaded
    ) -> GeneralSettingsModel {
        GeneralSettingsModel(
            store: store, mouseBox: MouseSettingsBox(store.settings.mouse),
            permissions: Permissions(isTrusted: { true }, requestTrust: { true }), tapStatus: ScrollTapStatus(),
            launchOutcome: launchOutcome, location: location, unavailableFolder: unavailableFolder,
            hooks: .init(
                prepareForRelaunch: { [unowned self] in events.append("prepare") },
                launchRelauncher: { [unowned self] in events.append("relauncher"); return true },
                terminate: { [unowned self] in events.append("terminate") },
                isLaunchAtLoginEnabled: { true },
                applyLanguage: { [unowned self] in events.append("language \($0)") },
                confirmEmptyFolder: { [unowned self] _ in
                    events.append("confirm")
                    return confirmEmpty
                },
                askAboutExisting: { [unowned self] in
                    asked.append($0)
                    return choice
                }))
    }

    private func folder(_ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func language(in file: URL) -> AppLanguage? {
        let reader = SettingsStore(fileURL: file)
        guard reader.load() == .loaded else { return nil }
        return reader.settings.general.language
    }

    @Test func anEmptyFolderGetsTheCurrentSettings() throws {
        let model = makeModel()
        let cloud = try folder("iCloud")
        model.moveSettings(to: cloud)
        let file = SettingsLocation.file(in: cloud)
        #expect(language(in: file) == .polish)
        #expect(store.fileURL == file)
        #expect(model.settingsFileURL == file)
        #expect(model.customFolder == cloud)
        #expect(location.folder?.path == cloud.path)
        #expect(asked.isEmpty)
        #expect(FileManager.default.fileExists(atPath: defaultFile.path), "the old file stays")
    }

    @Test func existingSettingsCanBeReplaced() throws {
        let cloud = try folder("iCloud")
        var old = AppSettings.defaults
        old.general.language = .english
        try SettingsStore(fileURL: SettingsLocation.file(in: cloud)).save(old)
        choice = .replace
        let model = makeModel()
        model.moveSettings(to: cloud)
        #expect(asked == [SettingsLocation.file(in: cloud)])
        #expect(language(in: SettingsLocation.file(in: cloud)) == .polish)
        #expect(events.isEmpty)
    }

    @Test func existingSettingsCanBeLoadedAndTheAppRestarts() throws {
        let cloud = try folder("iCloud")
        var saved = AppSettings.defaults
        saved.general.language = .english
        try SettingsStore(fileURL: SettingsLocation.file(in: cloud)).save(saved)
        let before = try Data(contentsOf: SettingsLocation.file(in: cloud))
        choice = .load
        let model = makeModel()
        model.moveSettings(to: cloud)
        #expect(store.fileURL == defaultFile, "the store keeps its file until exit; the new process loads the new one")
        #expect(try Data(contentsOf: SettingsLocation.file(in: cloud)) == before, "the loaded file is untouched")
        #expect(location.folder?.path == cloud.path)
        #expect(model.settingsFileURL == SettingsLocation.file(in: cloud))
        #expect(events == ["language english", "relauncher", "prepare", "terminate"])
    }

    @Test func cancellingTheQuestionChangesNothing() throws {
        let cloud = try folder("iCloud")
        try SettingsStore(fileURL: SettingsLocation.file(in: cloud)).save(.defaults)
        choice = nil
        let model = makeModel()
        model.moveSettings(to: cloud)
        #expect(store.fileURL == defaultFile)
        #expect(location.folder == nil)
        #expect(model.customFolder == nil)
    }

    @Test func aCorruptFileThereIsNotLoaded() throws {
        let cloud = try folder("iCloud")
        try Data("{broken".utf8).write(to: SettingsLocation.file(in: cloud))
        choice = .load
        let model = makeModel()
        model.moveSettings(to: cloud)
        #expect(try Data(contentsOf: SettingsLocation.file(in: cloud)) == Data("{broken".utf8), "not moved aside")
        #expect(try FileManager.default.contentsOfDirectory(atPath: cloud.path) == ["settings.json"])
        #expect(store.fileURL == defaultFile)
        #expect(store.settings.general.language == .polish)
        #expect(model.saveError != nil)
        #expect(location.folder == nil)
        #expect(events.isEmpty)
    }

    @Test func useDefaultGoesBackWithTheCurrentSettings() throws {
        let model = makeModel()
        model.moveSettings(to: try folder("iCloud"))
        try FileManager.default.removeItem(at: defaultFile)
        model.useDefaultLocation()
        #expect(store.fileURL == defaultFile)
        #expect(language(in: defaultFile) == .polish)
        #expect(location.folder == nil)
        #expect(model.customFolder == nil)
    }

    @Test func resolveFallsBackWhenTheFolderIsGone() throws {
        location.folder = dir.appendingPathComponent("gone", isDirectory: true)
        let resolved = location.resolve()
        #expect(resolved.url == defaultFile)
        #expect(resolved.unavailableFolder?.lastPathComponent == "gone")
        #expect(location.folder != nil, "remembered for the next launch")
        #expect(makeModel(unavailableFolder: resolved.unavailableFolder).launchNotice?.contains("gone") == true)
    }

    /// iCloud that does not deliver the file: launch goes on with the default file after the timeout.
    @Test(.timeLimit(.minutes(1))) func resolveDoesNotWaitForAFileThatIsSlowToArrive() throws {
        let cloud = try folder("slow")
        location.folder = cloud
        let started = Date()
        let resolved = location.resolve(timeout: 0.2) { _, _ in
            Thread.sleep(forTimeInterval: 3)
            return true
        }
        #expect(Date().timeIntervalSince(started) < 2)
        #expect(resolved.url == defaultFile)
        #expect(resolved.unavailableFolder == cloud)
    }

    @Test func resolveUsesThePickedFileOnceItIsRead() throws {
        let cloud = try folder("ready")
        location.folder = cloud
        let resolved = location.resolve(timeout: 5) { _, _ in true }
        #expect(resolved.url == SettingsLocation.file(in: cloud))
        #expect(resolved.unavailableFolder == nil)
        location.folder = nil
    }

    @Test func resolveTreatsAPickedFolderWithoutItsFileAsUnavailable() throws {
        let cloud = try folder("iCloud")
        location.folder = cloud
        let resolved = location.resolve()
        #expect(resolved.url == defaultFile, "iCloud offline or not synced: never start from defaults there")
        #expect(resolved.unavailableFolder == cloud)
        #expect(location.folder == cloud)
    }

    @Test func anEmptyFolderAfterALaunchWithoutSettingsAsksFirst() throws {
        confirmEmpty = false
        let model = makeModel(launchOutcome: .missingFile)
        let cloud = try folder("iCloud")
        model.moveSettings(to: cloud)
        #expect(events == ["confirm"])
        #expect(!FileManager.default.fileExists(atPath: SettingsLocation.file(in: cloud).path))
        #expect(location.folder == nil)
    }

    @Test func resolveUsesThePickedFolder() throws {
        let cloud = try folder("iCloud")
        try SettingsStore(fileURL: SettingsLocation.file(in: cloud)).save(.defaults)
        location.folder = cloud
        let resolved = location.resolve()
        #expect(resolved.url == SettingsLocation.file(in: cloud))
        #expect(resolved.unavailableFolder == nil)
    }

    @Test func anICloudPlaceholderCountsAsSettings() throws {
        let cloud = try folder("iCloud")
        try Data().write(to: cloud.appendingPathComponent(".settings.json.icloud"))
        #expect(SettingsLocation.hasSettings(in: cloud))
        #expect(SettingsLocation.isCloudPlaceholder(SettingsLocation.file(in: cloud)))
        #expect(!SettingsLocation.download(SettingsLocation.file(in: cloud), timeout: 0.1), "not an iCloud folder")
    }

    @Test func pathsReadLikeFinder() {
        let home = NSHomeDirectory()
        #expect(GeneralSettingsView.displayPath(URL(fileURLWithPath:
            home + "/Library/Mobile Documents/com~apple~CloudDocs/Backups/settings.json"))
            == "iCloud Drive/Backups/settings.json")
        #expect(GeneralSettingsView.displayPath(URL(fileURLWithPath: home + "/x/settings.json")) == "~/x/settings.json")
    }
}
