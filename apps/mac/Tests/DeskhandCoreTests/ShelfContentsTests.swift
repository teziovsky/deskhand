import Foundation
import Testing
@testable import DeskhandCore

@Suite struct ShelfContentsTests {
    private func file(_ path: String) -> ShelfFile {
        ShelfFile(id: UUID(), bookmark: Data(), path: path, appOwned: false)
    }

    private func paths(_ contents: ShelfContents) -> [[String]] {
        contents.entries.map { $0.files.map(\.path) }
    }

    @Test func singleDropIsOneItem() {
        var shelf = ShelfContents()
        shelf.add([file("/a")])
        #expect(shelf.entries.count == 1)
        #expect(shelf.entries[0].isStack == false)
    }

    @Test func multiDropIsOneStack() {
        var shelf = ShelfContents()
        let id = shelf.add([file("/a"), file("/b"), file("/c")])
        #expect(shelf.entries.count == 1)
        #expect(shelf.entries[0].files.count == 3)
        #expect(shelf.entries[0].id == id)
    }

    @Test func emptyDropAddsNothing() {
        var shelf = ShelfContents()
        #expect(shelf.add([]) == nil)
        #expect(shelf.entries.isEmpty)
    }

    @Test func newestFirst() {
        var shelf = ShelfContents()
        shelf.add([file("/a")])
        shelf.add([file("/b")])
        #expect(paths(shelf) == [["/b"], ["/a"]])
    }

    @Test func addingAFileAgainMovesIt() {
        var shelf = ShelfContents()
        shelf.add([file("/a")])
        shelf.add([file("/b")])
        shelf.add([file("/a")])
        #expect(paths(shelf) == [["/a"], ["/b"]])
    }

    @Test func addingAFileFromAStackTakesItOut() {
        var shelf = ShelfContents()
        shelf.add([file("/a"), file("/b")])
        shelf.add([file("/b")])
        #expect(paths(shelf) == [["/b"], ["/a"]])
    }

    @Test func dragOutRemovesUnlocked() throws {
        var shelf = ShelfContents()
        let addedId = shelf.add([file("/a")])
        let id = try #require(addedId)
        shelf.draggedOut(id)
        #expect(shelf.entries.isEmpty)
    }

    @Test func dragOutKeepsLocked() throws {
        var shelf = ShelfContents()
        let addedId = shelf.add([file("/a")])
        let id = try #require(addedId)
        shelf.setLocked(true, id)
        shelf.draggedOut(id)
        #expect(shelf.entries.count == 1)
    }

    @Test func dragOutOfOneFileFromStack() throws {
        var shelf = ShelfContents()
        shelf.add([file("/a"), file("/b"), file("/c")])
        let first = shelf.entries[0].files[0].id
        shelf.draggedOut(file: first)
        #expect(paths(shelf) == [["/b", "/c"]])
        shelf.draggedOut(file: shelf.entries[0].files[0].id)
        shelf.draggedOut(file: shelf.entries[0].files[0].id)
        #expect(shelf.entries.isEmpty)
    }

    @Test func dragOutOfOneFileFromLockedStackKeepsIt() throws {
        var shelf = ShelfContents()
        let addedId = shelf.add([file("/a"), file("/b")])
        let id = try #require(addedId)
        shelf.setLocked(true, id)
        shelf.draggedOut(file: shelf.entries[0].files[0].id)
        #expect(paths(shelf) == [["/a", "/b"]])
    }

    @Test func combineAddsToStack() throws {
        var shelf = ShelfContents()
        let addedId = shelf.add([file("/a")])
        let id = try #require(addedId)
        shelf.add([file("/x")])
        shelf.combine([file("/b"), file("/x")], into: id)
        #expect(paths(shelf) == [["/a", "/b", "/x"]])
    }

    @Test func mergeEntries() throws {
        var shelf = ShelfContents()
        let addedTarget = shelf.add([file("/a")])
        let target = try #require(addedTarget)
        let addedSource = shelf.add([file("/b"), file("/c")])
        let source = try #require(addedSource)
        shelf.merge(source, into: target)
        #expect(paths(shelf) == [["/a", "/b", "/c"]])
        #expect(shelf.entry(source) == nil)
    }

    @Test func mergeIntoItselfDoesNothing() throws {
        var shelf = ShelfContents()
        let addedId = shelf.add([file("/a"), file("/b")])
        let id = try #require(addedId)
        shelf.merge(id, into: id)
        #expect(paths(shelf) == [["/a", "/b"]])
    }

    @Test func splitKeepsPositionAndLock() throws {
        var shelf = ShelfContents()
        shelf.add([file("/y")])
        let addedStack = shelf.add([file("/a"), file("/b"), file("/c")])
        let stack = try #require(addedStack)
        shelf.add([file("/x")])
        shelf.setLocked(true, stack)
        shelf.split(stack)
        #expect(paths(shelf) == [["/x"], ["/a"], ["/b"], ["/c"], ["/y"]])
        #expect(shelf.entries[1...3].allSatisfy { $0.locked })
        #expect(!shelf.entries[0].locked)
    }

    @Test func toggleAllLocks() throws {
        var shelf = ShelfContents()
        let addedA = shelf.add([file("/a")])
        let first = try #require(addedA)
        shelf.add([file("/b")])
        shelf.setLocked(true, first)
        shelf.toggleAllLocks()
        #expect(shelf.entries.allSatisfy { $0.locked })
        shelf.toggleAllLocks()
        #expect(shelf.entries.allSatisfy { !$0.locked })
    }

    @Test func clearKeepsLocked() throws {
        var shelf = ShelfContents()
        let addedA = shelf.add([file("/a")])
        let first = try #require(addedA)
        shelf.add([file("/b")])
        shelf.setLocked(true, first)
        let removed = shelf.clear()
        #expect(removed.map { $0.files[0].path } == ["/b"])
        #expect(paths(shelf) == [["/a"]])
    }

    @Test func removeReturnsRemovedEntries() throws {
        var shelf = ShelfContents()
        let addedA = shelf.add([file("/a")])
        let first = try #require(addedA)
        shelf.add([file("/b")])
        let removed = shelf.remove([first])
        #expect(removed.map(\.id) == [first])
        #expect(paths(shelf) == [["/b"]])
    }

    @Test func removeFileFromStack() {
        var shelf = ShelfContents()
        shelf.add([file("/a"), file("/b")])
        shelf.removeFile(shelf.entries[0].files[0].id)
        #expect(paths(shelf) == [["/b"]])
    }

    @Test func renameStackAndUpdatePath() throws {
        var shelf = ShelfContents()
        let addedId = shelf.add([file("/a"), file("/b")])
        let id = try #require(addedId)
        shelf.rename(stack: id, to: "Faktury")
        let fileID = shelf.entries[0].files[0].id
        shelf.updatePath(file: fileID, to: "/moved/a", bookmark: Data([1]))
        #expect(shelf.entries[0].title == "Faktury")
        #expect(shelf.entries[0].files[0].path == "/moved/a")
        #expect(shelf.entries[0].files[0].bookmark == Data([1]))
    }

    @Test func roundTripsThroughJSON() throws {
        var shelf = ShelfContents()
        let addedId = shelf.add([file("/a"), file("/b")])
        let id = try #require(addedId)
        shelf.setLocked(true, id)
        shelf.add([file("/c")])
        let data = try JSONEncoder().encode(shelf)
        try #expect(JSONDecoder().decode(ShelfContents.self, from: data) == shelf)
    }
}
