import CoreServices
import Foundation

/// Tells the shelf when something changes in the folders its files live in, or in the Trash, so a file
/// deleted (or the Trash emptied) shows as missing right away. FSEvents, coalesced.
///
/// FSEvents watches a folder with everything below it, so a shelf file lying directly in the home folder
/// would report every write anywhere in it. The events are therefore read per file, off the main thread,
/// and only one that touches a watched folder itself reaches `onChange`.
final class ShelfFileWatcher {
    private let onChange: @MainActor () -> Void
    private var stream: FSEventStreamRef?
    private var watched: Set<String> = []
    private let queue = DispatchQueue(label: "com.teziovsky.deskhand.ShelfFileWatcher", qos: .utility)

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    /// Watches these folders (and the Trash); a no-op when they are the ones already watched.
    func watch(_ directories: Set<String>) {
        let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first?.path
        let paths = directories.union(trash.map { [$0] } ?? [])
        guard paths != watched else { return }
        stop()
        watched = paths
        guard !paths.isEmpty else { return }
        // The stream keeps the filter alive (retain/release below) for callbacks still on their way.
        let filter = Filter(directories: Set(paths.map(Self.canonical)), notify: onChange)
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(filter).toOpaque(), retain: Filter.retain,
            release: Filter.release, copyDescription: nil)
        let callback = Filter.callback
        let flags = kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagUseCFTypes
        guard let stream = FSEventStreamCreate(
            nil, callback, &context, Array(paths) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.3, FSEventStreamCreateFlags(flags))
        else { return }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    private func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    isolated deinit { stop() }

    /// FSEvents reports real paths (`/private/tmp/…`); a shelf file's path may go through a symlink.
    nonisolated static func canonical(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }

    /// Whether a change at `path` can concern a file directly in one of `directories`: the path is in such a
    /// folder, is such a folder, or is a folder above one (moved or deleted with everything in it).
    nonisolated static func concerns(_ path: String, directories: Set<String>) -> Bool {
        let path = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        if directories.contains(path) { return true }
        if directories.contains((path as NSString).deletingLastPathComponent) { return true }
        let below = path == "/" ? "/" : path + "/"
        return directories.contains { $0.hasPrefix(below) }
    }

    /// Runs on the stream's queue.
    private nonisolated final class Filter: Sendable {
        let directories: Set<String>
        let notify: @MainActor () -> Void

        init(directories: Set<String>, notify: @escaping @MainActor () -> Void) {
            self.directories = directories
            self.notify = notify
        }

        // C callbacks, declared here and not in `watch`: a closure written in main-actor code is checked to
        // run on the main actor, and the stream calls these on its own queue.
        static let callback: FSEventStreamCallback = { _, info, _, eventPaths, _, _ in
            guard let info else { return }
            let filter = Unmanaged<Filter>.fromOpaque(info).takeUnretainedValue()
            filter.received(unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? [])
        }

        static let retain: CFAllocatorRetainCallBack = { info in
            guard let info else { return nil }
            _ = Unmanaged<Filter>.fromOpaque(info).retain()
            return info
        }

        static let release: CFAllocatorReleaseCallBack = { info in
            guard let info else { return }
            Unmanaged<Filter>.fromOpaque(info).release()
        }

        func received(_ paths: [String]) {
            guard paths.contains(where: { ShelfFileWatcher.concerns($0, directories: directories) }) else { return }
            let notify = notify
            DispatchQueue.main.async { MainActor.assumeIsolated { notify() } }
        }
    }
}
