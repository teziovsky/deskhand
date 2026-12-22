import AppKit
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class ShelfDragOutTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("ShelfDragOutTests-\(UUID().uuidString)", isDirectory: true)

    private func makeModel(files: [[String]]) throws -> ShelfModel {
        let store = ShelfStore(directory: root.appendingPathComponent("storage"))
        let model = ShelfModel(store: store, importer: DropImporter(itemsDirectory: store.itemsDirectory))
        let folder = root.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for group in files.reversed() {
            let urls = try group.map { name -> URL in
                let url = folder.appendingPathComponent(name)
                try Data().write(to: url)
                return url
            }
            model.add(urls: urls)
        }
        return model
    }

    @Test func dragOffersCopyAndMoveLikeFinder() {
        // The receiving app picks: Finder moves on the same disk, copies to another; ⌘ moves, ⌥ copies.
        #expect(DragOutcome.outsideOperations == [.copy, .move, .generic])
    }

    @Test func cancelledDragKeepsItem() throws {
        let model = try makeModel(files: [["a.txt"]])
        let id = try #require(model.contents.entries.first?.id)
        #expect(!DragOutcome.shouldRemove(operation: []))
        model.dragEnded(tile: id, operation: [])
        #expect(model.contents.entries.count == 1)
    }

    @Test func completedDragRemovesUnlocked() throws {
        let model = try makeModel(files: [["a.txt"], ["b.txt"]])
        let id = try #require(model.contents.entries.first?.id)
        model.dragEnded(tile: id, operation: .copy)
        #expect(model.contents.entries.count == 1)
        #expect(model.contents.entry(id) == nil)
    }

    @Test func completedDragKeepsLocked() throws {
        let model = try makeModel(files: [["a.txt"]])
        let id = try #require(model.contents.entries.first?.id)
        model.toggleLock(id)
        model.dragEnded(tile: id, operation: .move)
        #expect(model.contents.entries.count == 1)
    }

    @Test func fileDraggedOutOfExpandedStack() throws {
        let model = try makeModel(files: [["a.txt", "b.txt"]])
        let stack = try #require(model.contents.entries.first)
        model.expandedStack = stack.id
        model.dragEnded(tile: stack.files[0].id, operation: .copy)
        #expect(model.contents.entries.first?.files.map(\.id) == [stack.files[1].id])
    }

    @Test func openAndRemoveWorkOnFilesInsideAnExpandedStack() throws {
        let model = try makeModel(files: [["a.txt", "b.txt", "c.txt"]])
        let stack = try #require(model.contents.entries.first)
        model.expandedStack = stack.id
        #expect(model.urls(forTiles: [stack.files[1].id]).map(\.lastPathComponent) == ["b.txt"])
        model.selection = [stack.files[0].id]
        model.removeSelection()
        #expect(model.contents.entries.first?.files.count == 2)
        #expect(model.selection.isEmpty)
    }

    @Test func selectionClicks() {
        let ids = (0..<4).map { _ in UUID() }
        var selection = ShelfSelection(order: ids)
        selection.click(ids[1], command: false, shift: false)
        #expect(selection.selected == [ids[1]])
        selection.click(ids[3], command: false, shift: true)
        #expect(selection.selected == Set(ids[1...3]))
        selection.click(ids[2], command: true, shift: false)
        #expect(selection.selected == [ids[1], ids[3]])
        selection.click(ids[0], command: false, shift: false)
        #expect(selection.selected == [ids[0]])
    }
}

@MainActor @Suite struct ShelfDropStateTests {
    @Test func staleTileFramesAreIgnored() {
        let state = ShelfDropState()
        let gone = UUID()
        let present = UUID()
        state.tileFrames[gone] = CGRect(x: 0, y: 0, width: 92, height: 112)
        state.tileFrames[present] = CGRect(x: 100, y: 0, width: 92, height: 112)
        #expect(state.tile(at: CGPoint(x: 10, y: 10), among: [present]) == nil)
        #expect(state.tile(at: CGPoint(x: 110, y: 10), among: [present]) == present)
    }

    @Test func tilesScrolledOutOfTheGridAreIgnored() {
        let state = ShelfDropState()
        let hidden = UUID()
        state.gridViewport = CGRect(x: 0, y: 50, width: 300, height: 200)
        state.tileFrames[hidden] = CGRect(x: 0, y: 0, width: 92, height: 112)  // its top half is under the header
        #expect(state.tile(at: CGPoint(x: 10, y: 20), among: [hidden]) == nil)
        #expect(state.tile(at: CGPoint(x: 10, y: 80), among: [hidden]) == hidden)
    }
}

extension ShelfDragOutTests {
    @Test func doubleClickOnAStackOpensAllItsFiles() throws {
        var opened: [[URL]] = []
        let store = ShelfStore(directory: root.appendingPathComponent("dc"))
        let model = ShelfModel(
            store: store, importer: DropImporter(itemsDirectory: store.itemsDirectory),
            workspace: ShelfWorkspace(open: { opened.append($0) }, reveal: { _ in }, rename: { url, _ in url }))
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts"), URL(fileURLWithPath: "/etc/shells")])
        let id = try #require(model.contents.entries.first?.id)
        model.doubleClicked(id, reveal: false)
        #expect(opened.first?.count == 2)
        #expect(model.expandedStack == nil)
    }

    @Test func mergeIntoAMissingTileReportsFailure() throws {
        let model = try makeModelForMerge()
        let id = try #require(model.contents.entries.first?.id)
        #expect(!model.merge(id, into: UUID()))
        #expect(model.contents.entries.count == 1)
    }

    private func makeModelForMerge() throws -> ShelfModel {
        let store = ShelfStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("ShelfMerge-\(UUID().uuidString)"))
        let model = ShelfModel(store: store, importer: DropImporter(itemsDirectory: store.itemsDirectory))
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        return model
    }
}

extension ShelfDragOutTests {
    @Test func dragTakesTheWholeSelectionWhenThePressedTileIsInIt() {
        let ids = (0..<4).map { _ in UUID() }
        #expect(ShelfSelection.dragTiles(pressed: ids[2], selection: [ids[3], ids[0], ids[2]], order: ids)
            == [ids[0], ids[2], ids[3]])
        #expect(ShelfSelection.dragTiles(pressed: ids[1], selection: [ids[0], ids[2]], order: ids) == [ids[1]])
    }

    @Test func endingADragOfSeveralTilesRemovesEachUnlockedOne() throws {
        let model = try makeModel(files: [["a.txt"], ["b.txt"], ["c.txt"]])
        let ids = model.contents.entries.map(\.id)
        model.toggleLock(ids[1])
        model.dragEnded(tiles: ids, operation: .copy)
        #expect(model.contents.entries.map(\.id) == [ids[1]])
    }

    @Test func mergingSeveralTilesIntoOne() throws {
        let model = try makeModel(files: [["a.txt"], ["b.txt"], ["c.txt"]])
        let ids = model.contents.entries.map(\.id)
        #expect(model.merge([ids[1], ids[2], ids[0]], into: ids[0]))
        #expect(model.contents.entries.count == 1)
        #expect(model.contents.entries[0].files.count == 3)
    }
}
