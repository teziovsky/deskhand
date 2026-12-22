import Foundation

public enum LoadOutcome: Equatable, Sendable {
    case loaded
    case missingFile
    /// The file could not be decoded; it was moved to `backupURL` (nil if moving it failed).
    case corrupt(backupURL: URL?)
    /// The file is there but could not be read (an iCloud file that is not downloaded, a disk that is away).
    case unreadable
    /// Loaded, but the values at `invalid` (e.g. `mouse.profiles[1].match`) did not decode and were replaced
    /// by their defaults or left out. The file as it was is copied to `backupURL` (nil if copying failed).
    case repaired(backupURL: URL?, invalid: [String])
}

/// What `load` does with the in-memory settings when the file is corrupt, missing or unreadable.
public enum CorruptFilePolicy: Sendable {
    /// Launch: start from defaults.
    case useDefaults
    /// Reload: keep the settings already in memory.
    case keepCurrent
}

public enum SettingsStoreError: Error, Equatable {
    /// The settings in memory are defaults standing in for a file that could not be read: writing them
    /// would destroy the real settings. A load that succeeds, or another file, lifts this.
    case fileUnreadable
}

/// Spreads out the disk writes of a burst of saves (a slider being dragged, a name being typed): the first
/// save is written at once, later ones within `interval` only change the settings in memory and ask for one
/// write when the interval is over.
public struct WriteThrottle {
    public var interval: TimeInterval
    public var now: () -> TimeInterval
    /// Asks the owner to call `flushDeferredWrite()` after this many seconds.
    public var requestFlush: (TimeInterval) -> Void

    public init(interval: TimeInterval, now: @escaping () -> TimeInterval, requestFlush: @escaping (TimeInterval) -> Void) {
        self.interval = interval
        self.now = now
        self.requestFlush = requestFlush
    }
}

public final class SettingsStore {
    public static let defaultURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("Deskhand", isDirectory: true)
            .appendingPathComponent("settings.json")
    }()

    public private(set) var settings: AppSettings = .defaults
    /// The file read and written; a folder the user picked (e.g. iCloud Drive) or `defaultURL`.
    public private(set) var fileURL: URL
    /// Where `ShortcutsExport` goes after every load and save; nil writes none (tests, previews).
    public let exportURL: URL?

    /// The export next to the default settings file: readable by scripts wherever the settings live.
    public static let defaultExportURL = defaultURL.deletingLastPathComponent().appendingPathComponent("shortcuts.json")

    public init(fileURL: URL = SettingsStore.defaultURL, exportURL: URL? = nil) {
        self.fileURL = fileURL
        self.exportURL = exportURL
    }

    /// Nil: every save is written at once (tests, tools).
    public var throttle: WriteThrottle?
    /// A write that had been put off failed (the save that asked for it has long returned).
    public var onDeferredWriteError: ((Error) -> Void)?
    /// True while defaults stand in for a file that could not be read; `save` refuses then.
    public private(set) var savingBlocked = false
    private var lastWrite: TimeInterval?
    private var hasUnwrittenChanges = false
    private var flushRequested = false

    /// Loads settings from disk. A missing file yields defaults. A corrupt file is moved aside to
    /// `<name>.broken-<timestamp>`. A file with some invalid values is loaded without them, copied to
    /// `<name>.original-<timestamp>` and written back repaired. For a corrupt, missing or unreadable file
    /// `policy` decides between defaults and the settings already in memory; defaults standing in for an
    /// unreadable file are never saved over it (`savingBlocked`).
    @discardableResult
    public func load(onCorrupt policy: CorruptFilePolicy = .useDefaults) -> LoadOutcome {
        // What this session changed goes to disk first; the next save is written at once again.
        try? flush()
        lastWrite = nil
        defer { writeExport() }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            let missing = !FileManager.default.fileExists(atPath: fileURL.path)
            if policy == .useDefaults {
                settings = .defaults
                savingBlocked = !missing
            }
            return missing ? .missingFile : .unreadable
        }
        do {
            let decoded = try LenientDecoding.collect { try JSONDecoder().decode(AppSettings.self, from: data) }
            settings = decoded.value.normalized()
            savingBlocked = false
            guard !decoded.invalid.isEmpty else { return .loaded }
            let backupURL = BrokenFileBackup.copyAside(fileURL)
            // Written back at once, so the next launch finds a clean file and makes no second copy.
            try? write(settings)
            return .repaired(backupURL: backupURL, invalid: decoded.invalid)
        } catch {
            let backupURL = backUpBrokenFile()
            if policy == .useDefaults { settings = .defaults }
            savingBlocked = false
            return .corrupt(backupURL: backupURL)
        }
    }

    /// Takes the settings and writes them to disk: at once, or (with a `throttle`, within its interval
    /// after the last write) a moment later. A write that fails at once throws and changes nothing.
    public func save(_ settings: AppSettings) throws {
        guard !savingBlocked else { throw SettingsStoreError.fileUnreadable }
        let normalized = settings.normalized()
        if let throttle, let lastWrite, case let elapsed = throttle.now() - lastWrite, elapsed < throttle.interval {
            self.settings = normalized
            hasUnwrittenChanges = true
            if !flushRequested {
                flushRequested = true
                throttle.requestFlush(throttle.interval - elapsed)
            }
            return
        }
        try write(normalized)
        self.settings = normalized
        writeExport()
    }

    /// Writes changes a throttled save left in memory, now (before quitting, or when one must be on disk).
    public func flush() throws {
        guard hasUnwrittenChanges else { return }
        try write(settings)
        writeExport()
    }

    /// The owner of the `throttle` calls this when the delay it was asked for is over.
    public func flushDeferredWrite() {
        flushRequested = false
        do {
            try flush()
        } catch {
            onDeferredWriteError?(error)
        }
    }

    private func write(_ settings: AppSettings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        hasUnwrittenChanges = false
        lastWrite = throttle?.now()
    }

    /// A failed export never fails a load or save: the settings matter, the export is a convenience.
    private func writeExport() {
        guard let exportURL else { return }
        try? ShortcutsExport.write(settings, to: exportURL)
    }

    /// Points the store at another file. Nothing is read from it or written to it: `load` takes the file's
    /// settings, `save` writes the current ones there.
    public func relocate(to url: URL) {
        // Changes still in memory belong to the file they were made for.
        try? flush()
        fileURL = url
        lastWrite = nil
        savingBlocked = false
    }

    private func backUpBrokenFile() -> URL? {
        BrokenFileBackup.moveAside(fileURL)
    }
}
