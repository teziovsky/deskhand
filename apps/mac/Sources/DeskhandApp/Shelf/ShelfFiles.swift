import Foundation
import DeskhandCore

/// Turns URLs into shelf references and finds them again, following renames and moves.
nonisolated enum ShelfFiles {
    enum Resolution: Equatable {
        /// The file exists at `url`; `refreshed` carries a new path and bookmark when it moved.
        case present(URL, refreshed: ShelfFile?)
        case missing
    }

    static func make(_ url: URL, appOwned: Bool = false) -> ShelfFile {
        let bookmark = (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
        return ShelfFile(bookmark: bookmark ?? Data(), path: url.path, appOwned: appOwned)
    }

    static func resolve(_ file: ShelfFile) -> Resolution {
        if let url = resolveBookmark(file.bookmark), exists(url) {
            guard !Self.samePath(url.path, file.path) else { return .present(url, refreshed: nil) }
            var refreshed = make(url, appOwned: file.appOwned)
            refreshed = ShelfFile(id: file.id, bookmark: refreshed.bookmark, path: url.path, appOwned: file.appOwned)
            return .present(url, refreshed: refreshed)
        }
        let url = URL(fileURLWithPath: file.path)
        return exists(url) ? .present(url, refreshed: nil) : .missing
    }

    private static func resolveBookmark(_ data: Data) -> URL? {
        guard !data.isEmpty else { return nil }
        var stale = false
        return try? URL(
            resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
            relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    private static func samePath(_ lhs: String, _ rhs: String) -> Bool {
        let resolved = { (path: String) in URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
        return resolved(lhs) == resolved(rhs)
    }

    /// A file in the Trash counts as gone: the user threw it away.
    private static func exists(_ url: URL) -> Bool {
        !url.path.contains("/.Trash/") && FileManager.default.fileExists(atPath: url.path)
    }
}
