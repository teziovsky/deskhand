import Foundation
import Testing
@testable import DeskhandCore

@Suite struct ShelfStoreTests {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("ShelfStoreTests-\(UUID().uuidString)", isDirectory: true)

    private var fileURL: URL { directory.appendingPathComponent("shelf.json") }

    @Test func missingFileStartsEmpty() {
        let (state, outcome) = ShelfStore(directory: directory).load()
        #expect(outcome == .missingFile)
        #expect(state == ShelfState())
    }

    @Test func savesAndLoads() throws {
        var state = ShelfState()
        state.contents.add([ShelfFile(bookmark: Data([1, 2]), path: "/a", appOwned: false)])
        state.floatingFrames["0,0,1800,1169"] = CGRect(x: 10, y: 20, width: 320, height: 300)
        try ShelfStore(directory: directory).save(state)
        let (loaded, outcome) = ShelfStore(directory: directory).load()
        #expect(outcome == .loaded)
        #expect(loaded == state)
    }

    @Test func corruptFileIsBackedUpAndShelfStartsEmpty() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: fileURL)
        let (state, outcome) = ShelfStore(directory: directory).load()
        guard case .corrupt(let backupURL?) = outcome else {
            Issue.record("expected a backup, got \(outcome)")
            return
        }
        #expect(FileManager.default.fileExists(atPath: backupURL.path))
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
        #expect(state == ShelfState())
    }

    @Test func itemsDirectoryIsInsideStorage() {
        let store = ShelfStore(directory: directory)
        #expect(store.itemsDirectory == directory.appendingPathComponent("Shelf Items", isDirectory: true))
        #expect(store.fileURL == fileURL)
    }
}
