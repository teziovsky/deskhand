import Foundation
import Synchronization
import DeskhandCore

/// Where the settings file lives: the default file in Application Support, or `settings.json` in a folder the user
/// picked (e.g. iCloud Drive, so the settings survive a reinstall). The folder is remembered in UserDefaults,
/// since it can't be kept in the file it points to.
struct SettingsLocation {
    static let fileName = "settings.json"
    static let folderKey = "settingsFolder"

    let defaults: UserDefaults
    /// The file used without a picked folder (tests point it elsewhere).
    var defaultFile: URL = SettingsStore.defaultURL

    /// The picked folder; nil means the default file.
    var folder: URL? {
        get { defaults.string(forKey: Self.folderKey).map { URL(fileURLWithPath: $0, isDirectory: true) } }
        nonmutating set {
            if let newValue { defaults.set(newValue.path, forKey: Self.folderKey) } else {
                defaults.removeObject(forKey: Self.folderKey)
            }
        }
    }

    static func file(in folder: URL) -> URL {
        folder.appendingPathComponent(fileName)
    }

    /// The file to open at launch, and the picked folder when it can't be used right now (then the default file
    /// stands in, and the folder stays remembered for the next launch).
    ///
    /// Picking a folder always writes the file, so a picked folder without a readable file means iCloud is offline
    /// or not synced yet: starting from defaults then would overwrite the real settings with the first save.
    ///
    /// Launch waits for this, so it waits at most `timeout`: a file iCloud has not delivered by then counts as
    /// unavailable, like an offline one.
    func resolve(
        timeout: TimeInterval = SettingsLocation.launchTimeout,
        isReadable: @escaping @Sendable (URL, TimeInterval) -> Bool = SettingsLocation.fetchAndRead
    ) -> (url: URL, unavailableFolder: URL?) {
        guard let folder else { return (defaultFile, nil) }
        let file = Self.file(in: folder)
        // On another thread: reading a file that is still in iCloud blocks until it is here, however long.
        let done = DispatchSemaphore(value: 0)
        let readable = Mutex(false)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = isReadable(file, timeout)
            readable.withLock { $0 = result }
            done.signal()
        }
        guard done.wait(timeout: .now() + timeout) == .success, readable.withLock({ $0 }) else {
            return (defaultFile, folder)
        }
        return (file, nil)
    }

    /// How long launch waits for a settings file in iCloud before starting with the default file.
    static let launchTimeout: TimeInterval = 3

    /// An evicted file is fetched first; reading a dataless file also asks iCloud for it.
    nonisolated static func fetchAndRead(_ file: URL, timeout: TimeInterval) -> Bool {
        download(file, timeout: timeout)
        return (try? Data(contentsOf: file)) != nil
    }

    /// True when the folder holds settings, downloaded or still in iCloud.
    static func hasSettings(in folder: URL, fileManager: FileManager = .default) -> Bool {
        let file = file(in: folder)
        return fileManager.fileExists(atPath: file.path) || isCloudPlaceholder(file, fileManager: fileManager)
    }

    /// iCloud Drive keeps an evicted file as `.<name>.icloud` next to where the file would be.
    nonisolated static func isCloudPlaceholder(_ file: URL, fileManager: FileManager = .default) -> Bool {
        guard !fileManager.fileExists(atPath: file.path) else { return false }
        let placeholder = file.deletingLastPathComponent().appendingPathComponent(".\(file.lastPathComponent).icloud")
        return fileManager.fileExists(atPath: placeholder.path)
    }

    /// Asks iCloud for the file and waits for it (a settings file is small); false if it didn't arrive in time.
    @discardableResult
    nonisolated static func download(_ file: URL, fileManager: FileManager = .default, timeout: TimeInterval = 10) -> Bool {
        guard isCloudPlaceholder(file, fileManager: fileManager) else { return true }
        try? fileManager.startDownloadingUbiquitousItem(at: file)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if fileManager.fileExists(atPath: file.path) { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return fileManager.fileExists(atPath: file.path)
    }

    /// The iCloud Drive folder, where the folder picker starts; nil when iCloud Drive is off.
    static var iCloudDrive: URL? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
