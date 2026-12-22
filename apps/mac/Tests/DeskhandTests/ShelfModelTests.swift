import AppKit
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class ShelfModelTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("ShelfModelTests-\(UUID().uuidString)", isDirectory: true)
    private var opened: [[URL]] = []
    private var revealed: [[URL]] = []
    private var renamed: [(URL, String)] = []

    private var storage: URL { root.appendingPathComponent("storage", isDirectory: true) }
    private var userFiles: URL { root.appendingPathComponent("files", isDirectory: true) }

    init() throws {
        try FileManager.default.createDirectory(at: userFiles, withIntermediateDirectories: true)
    }

    private func makeModel() -> ShelfModel {
        let store = ShelfStore(directory: storage)
        let workspace = ShelfWorkspace(
            open: { [unowned self] in opened.append($0) },
            reveal: { [unowned self] in revealed.append($0) },
            rename: { [unowned self] url, name in
                renamed.append((url, name))
                let target = url.deletingLastPathComponent().appendingPathComponent(name)
                try FileManager.default.moveItem(at: url, to: target)
                return target
            })
        return ShelfModel(store: store, importer: DropImporter(itemsDirectory: store.itemsDirectory),
            workspace: workspace)
    }

    private func userFile(_ name: String) throws -> URL {
        let url = userFiles.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }

    @Test func addSavesImmediately() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt")])
        #expect(makeModel().contents.entries.count == 1)
    }

    @Test func addFromPasteboardNotifiesOnAdded() throws {
        let model = makeModel()
        var added = 0
        model.onAdded = { added += 1 }
        let pasteboard = NSPasteboard(name: .init("ShelfModelTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([try userFile("a.txt") as NSURL, try userFile("b.txt") as NSURL])
        #expect(model.add(from: pasteboard))
        #expect(added == 1)
        #expect(model.contents.entries.first?.files.count == 2)
        pasteboard.clearContents()
        #expect(!model.add(from: pasteboard))
        #expect(added == 1)
    }

    @Test func refreshMissingMarksDeletedFiles() throws {
        let model = makeModel()
        let gone = try userFile("gone.txt")
        model.add(urls: [gone])
        model.add(urls: [try userFile("kept.txt")])
        try FileManager.default.removeItem(at: gone)
        model.refreshMissing()
        let goneID = try #require(model.contents.entries.last?.files.first?.id)
        #expect(model.missing == [goneID])
    }

    @Test func removeMissingDropsOnlyMissing() throws {
        let model = makeModel()
        let gone = try userFile("gone.txt")
        model.add(urls: [gone, try userFile("stays.txt")])
        try FileManager.default.removeItem(at: gone)
        model.refreshMissing()
        model.removeMissing()
        #expect(model.contents.entries.map { $0.files.map(\.path) }
            == [[userFiles.appendingPathComponent("stays.txt").path]])
        #expect(model.missing.isEmpty)
    }

    @Test func openUsesResolvedURLs() throws {
        let model = makeModel()
        let url = try userFile("a.txt")
        model.add(urls: [url])
        let moved = userFiles.appendingPathComponent("moved.txt")
        try FileManager.default.moveItem(at: url, to: moved)
        model.open([try #require(model.contents.entries.first?.id)])
        #expect(opened.first?.map(\.lastPathComponent) == ["moved.txt"])
    }

    @Test func renameStackChangesTitleOnly() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt"), try userFile("b.txt")])
        let id = try #require(model.contents.entries.first?.id)
        try model.rename(id, to: "Faktury")
        #expect(model.contents.entries.first?.title == "Faktury")
        #expect(renamed.isEmpty)
        #expect(FileManager.default.fileExists(atPath: userFiles.appendingPathComponent("a.txt").path))
    }

    @Test func renameFileUsesWorkspaceAndRefreshesPath() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt")])
        let id = try #require(model.contents.entries.first?.id)
        try model.rename(id, to: "b.txt")
        #expect(renamed.map(\.1) == ["b.txt"])
        #expect(model.contents.entries.first?.files.first?.path.hasSuffix("/b.txt") == true)
    }

    @Test func renameRejectsBadNames() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt")])
        let id = try #require(model.contents.entries.first?.id)
        #expect(throws: ShelfModel.RenameError.self) { try model.rename(id, to: "a/b") }
        #expect(throws: ShelfModel.RenameError.self) { try model.rename(id, to: "  ") }
        #expect(throws: ShelfModel.RenameError.self) { try model.rename(id, to: "a:b") }
        #expect(renamed.isEmpty)
    }

    @Test func saveFailureKeepsStateAndReportsError() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt")])
        #expect(model.saveError == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: storage.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: storage.path) }
        model.add(urls: [try userFile("b.txt")])
        #expect(model.contents.entries.count == 2)
        #expect(model.saveError != nil)
    }

    @Test func remembersFramePerArrangement() {
        let model = makeModel()
        model.setFloatingFrame(CGRect(x: 1, y: 2, width: 3, height: 4), for: "one")
        model.setFloatingFrame(CGRect(x: 5, y: 6, width: 7, height: 8), for: "two")
        let reloaded = makeModel()
        #expect(reloaded.floatingFrame(for: "one") == CGRect(x: 1, y: 2, width: 3, height: 4))
        #expect(reloaded.floatingFrame(for: "two") == CGRect(x: 5, y: 6, width: 7, height: 8))
        #expect(reloaded.floatingFrame(for: "three") == nil)
    }

    @Test func draggedOutRemovesUnlockedAndKeepsLocked() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt")])
        model.add(urls: [try userFile("b.txt")])
        let locked = try #require(model.contents.entries.first?.id)
        let unlocked = try #require(model.contents.entries.last?.id)
        model.toggleLock(locked)
        model.draggedOut(locked)
        model.draggedOut(unlocked)
        #expect(model.contents.entries.map(\.id) == [locked])
    }
}

extension ShelfModelTests {
    @Test func removedEntriesComeBack() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt")])
        model.add(urls: [try userFile("b.txt"), try userFile("c.txt")])
        let ids = model.contents.entries.map(\.id)
        model.remove([ids[0]])
        #expect(model.restoreLastRemoved())
        #expect(model.contents.entries.map(\.id) == ids)
        #expect(!model.restoreLastRemoved())
    }

    @Test func restoreKeepsLocksAndBatches() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt")])
        model.add(urls: [try userFile("b.txt")])
        let ids = model.contents.entries.map(\.id)
        model.toggleLock(ids[1])
        model.toggleLock(ids[1])
        model.toggleLock(ids[0])
        model.clear()  // removes only b (a is locked)
        model.remove([ids[1]])
        #expect(model.restoreLastRemoved())
        #expect(model.contents.entries.count == 2)
        #expect(model.contents.entry(ids[0])?.locked == true)
    }

    @Test func dragOutOfOneFileCanBeRestored() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt"), try userFile("b.txt")])
        let stack = try #require(model.contents.entries.first)
        model.expandedStack = stack.id
        model.dragEnded(tile: stack.files[0].id, operation: .copy)
        #expect(model.restoreLastRemoved())
        #expect(model.contents.entries.flatMap(\.files).count == 2)
    }

    @Test func onlyTwentyBatchesAreKept() throws {
        let model = makeModel()
        for index in 0..<25 {
            model.add(urls: [try userFile("f\(index).txt")])
            model.remove([try #require(model.contents.entries.first?.id)])
        }
        var restored = 0
        while model.restoreLastRemoved() { restored += 1 }
        #expect(restored == 20)
    }

    @Test func saveClipboardAddsItsContent() {
        let model = makeModel()
        let pasteboard = NSPasteboard(name: .init("ShelfModelTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("notatka", forType: .string)
        #expect(model.saveClipboard(from: pasteboard))
        #expect(model.contents.entries.count == 1)
    }

    @Test func restoringABatchAlreadyBackSkipsToTheNextOne() throws {
        let model = makeModel()
        let fileA = try userFile("a.txt")
        model.add(urls: [fileA])
        let first = try #require(model.contents.entries.first)
        model.remove([first.id])
        model.add(urls: [fileA])  // a is back by hand, with a new entry
        model.add(urls: [try userFile("b.txt")])
        let second = try #require(model.contents.entries.first)
        model.remove([second.id])
        #expect(model.restoreLastRemoved())   // b back
        #expect(model.contents.entries.count == 2)
        #expect(!model.restoreLastRemoved())  // a's batch is skipped: a is already there
    }

    @Test func combineCountsAsAdded() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt")])
        var added = 0
        model.onAdded = { added += 1 }
        let pasteboard = NSPasteboard(name: .init("ShelfModelTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([try userFile("b.txt") as NSURL])
        #expect(model.combine(from: pasteboard, into: try #require(model.contents.entries.first?.id)))
        #expect(added == 1)
    }

    /// A stack can be opened to see the files inside it.
    @Test func aStackOpensToShowItsFilesAndASingleFileDoesNot() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt"), try userFile("b.txt")])
        model.add(urls: [try userFile("c.txt")])
        let stack = try #require(model.contents.entries.first { $0.isStack }?.id)
        let single = try #require(model.contents.entries.first { !$0.isStack }?.id)
        model.selection = [single]
        model.expand(single)
        #expect(model.expandedStack == nil)
        model.expand(stack)
        #expect(model.expandedStack == stack)
        #expect(model.selection.isEmpty)
    }

    /// An X on the item takes it off the shelf; inside a stack it takes that one file.
    @Test func theItemsXRemovesTheItemOrTheFileInAnOpenStack() throws {
        let model = makeModel()
        model.add(urls: [try userFile("a.txt"), try userFile("b.txt")])
        model.add(urls: [try userFile("c.txt")])
        let stack = try #require(model.contents.entries.first { $0.isStack })
        let single = try #require(model.contents.entries.first { !$0.isStack }?.id)
        model.removeShown(single)
        #expect(model.contents.entries.count == 1)
        model.expand(stack.id)
        model.removeShown(try #require(stack.files.first?.id))
        #expect(model.contents.entries.first?.files.count == 1)
    }

    /// A file deleted while it is on the shelf shows as missing right away.
    @Test func aFileDeletedFromDiskShowsAsMissingWithoutReopening() async throws {
        let model = makeModel()
        let url = try userFile("deleted.txt")
        model.add(urls: [url])
        let id = try #require(model.contents.entries.first?.files.first?.id)
        #expect(model.missing.isEmpty)
        try FileManager.default.removeItem(at: url)
        for _ in 0..<40 where !model.missing.contains(id) {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(model.missing.contains(id))
    }

    @Test func removingAMissingFileForgetsItIsMissing() throws {
        let model = makeModel()
        let url = try userFile("gone.txt")
        model.add(urls: [url])
        try FileManager.default.removeItem(at: url)
        model.refreshMissing()
        #expect(!model.missing.isEmpty)
        model.clear()
        #expect(model.missing.isEmpty)
    }
}
