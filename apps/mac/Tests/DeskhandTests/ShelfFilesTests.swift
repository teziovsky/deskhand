import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite struct ShelfFilesTests {
    private let directory: URL = {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShelfFilesTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private func makeFile(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("hello".utf8).write(to: url)
        return url
    }

    @Test func presentFileResolvesWithoutRefresh() throws {
        let url = try makeFile("a.txt")
        let file = ShelfFiles.make(url)
        #expect(file.path == url.path)
        #expect(!file.bookmark.isEmpty)
        guard case .present(let resolved, nil) = ShelfFiles.resolve(file) else {
            Issue.record("expected present without refresh")
            return
        }
        #expect(resolved.lastPathComponent == "a.txt")
    }

    @Test func followsRenamedFile() throws {
        let url = try makeFile("before.txt")
        let file = ShelfFiles.make(url)
        let renamed = directory.appendingPathComponent("after.txt")
        try FileManager.default.moveItem(at: url, to: renamed)
        guard case .present(let resolved, let refreshed?) = ShelfFiles.resolve(file) else {
            Issue.record("expected a refreshed reference")
            return
        }
        #expect(resolved.lastPathComponent == "after.txt")
        #expect(refreshed.path.hasSuffix("/after.txt"))
        #expect(refreshed.id == file.id)
    }

    @Test func deletedFileIsMissing() throws {
        let url = try makeFile("gone.txt")
        let file = ShelfFiles.make(url)
        try FileManager.default.removeItem(at: url)
        #expect(ShelfFiles.resolve(file) == .missing)
    }

    @Test func fileWithoutBookmarkFallsBackToPath() throws {
        let url = try makeFile("plain.txt")
        let file = ShelfFile(bookmark: Data(), path: url.path, appOwned: false)
        guard case .present(let resolved, _) = ShelfFiles.resolve(file) else {
            Issue.record("expected present")
            return
        }
        #expect(resolved.path == url.path)
    }

    @Test func fileInTrashIsMissing() {
        let file = ShelfFile(bookmark: Data(), path: NSHomeDirectory() + "/.Trash/x.txt", appOwned: false)
        #expect(ShelfFiles.resolve(file) == .missing)
    }
}
