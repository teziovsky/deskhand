import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class ShelfFileWatcherTests {
    private let directories: Set<String> = ["/Users/me", "/Users/me/Documents/Work"]

    @Test func aChangeInAWatchedFolderConcernsTheShelf() {
        #expect(ShelfFileWatcher.concerns("/Users/me/notes.txt", directories: directories))
        #expect(ShelfFileWatcher.concerns("/Users/me/Documents/Work/plan.pdf", directories: directories))
        // The folder itself, and a folder above it (moved or deleted with everything in it).
        #expect(ShelfFileWatcher.concerns("/Users/me/Documents/Work", directories: directories))
        #expect(ShelfFileWatcher.concerns("/Users/me/Documents/Work/", directories: directories))
        #expect(ShelfFileWatcher.concerns("/Users/me/Documents", directories: directories))
    }

    /// A shelf file directly in the home folder: everything else written below it is not its business.
    @Test func aChangeDeeperDownDoesNot() {
        #expect(!ShelfFileWatcher.concerns("/Users/me/Library/Caches/app/blob.db", directories: directories))
        #expect(!ShelfFileWatcher.concerns("/Users/me/Documents/Other/file.txt", directories: directories))
        #expect(!ShelfFileWatcher.concerns("/Users/me/Documents/Work/sub/deep.txt", directories: directories))
        #expect(!ShelfFileWatcher.concerns("/Users/meadow/file.txt", directories: directories))
    }

    /// The real stream: a file deleted in the watched folder is reported, writes deeper down are not.
    @Test(.timeLimit(.minutes(1))) func reportsOnlyChangesInTheWatchedFolder() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShelfFileWatcherTests-\(UUID().uuidString)", isDirectory: true)
        let deep = root.appendingPathComponent("a/b", isDirectory: true)
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("on-the-shelf.txt")
        try Data("x".utf8).write(to: file)

        // FSEvents may still deliver the setup above to a stream started right after it: let it pass.
        try await Task.sleep(for: .seconds(1))
        var changes = 0
        let watcher = ShelfFileWatcher { changes += 1 }
        watcher.watch([root.path])
        try await Task.sleep(for: .seconds(1))
        changes = 0

        for index in 0..<5 {
            try Data("\(index)".utf8).write(to: deep.appendingPathComponent("noise-\(index).txt"))
        }
        try await Task.sleep(for: .seconds(1.5))
        #expect(changes == 0)

        try FileManager.default.removeItem(at: file)
        for _ in 0..<40 where changes == 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(changes > 0)
    }

    @Test func thumbnailsAreOnlyCapturedWhenAShortcutShowsThem() {
        var settings = SwitcherSettings()
        settings.shortcuts = [SwitcherShortcut(name: "List")]
        #expect(!SwitcherModule.usesThumbnails(settings))
        settings.shortcuts[0].view = .thumbnails
        #expect(SwitcherModule.usesThumbnails(settings))
    }
}
