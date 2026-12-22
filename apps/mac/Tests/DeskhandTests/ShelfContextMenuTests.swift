import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite struct ShelfContextMenuTests {
    private func entry(files: Int, locked: Bool = false) -> ShelfEntry {
        ShelfEntry(files: (0..<files).map { ShelfFile(bookmark: Data(), path: "/f\($0)", appOwned: false) },
            locked: locked)
    }

    @Test func fileMenuOrder() {
        #expect(ShelfMenuItem.items(for: entry(files: 1), allMissing: false, insideStack: false) == [
            .open, .openWith, .quickLook, .showInFinder, .separator,
            .rename, .share, .copy, .separator, .lock(false), .remove
        ])
    }

    @Test func stackMenuHasExpandAndSplit() {
        #expect(ShelfMenuItem.items(for: entry(files: 3), allMissing: false, insideStack: false) == [
            .open, .openWith, .quickLook, .showInFinder, .separator,
            .expandStack, .splitStack, .rename, .share, .copy, .separator, .lock(false), .remove
        ])
    }

    @Test func missingMenuOnlyRemoveAndLock() {
        #expect(ShelfMenuItem.items(for: entry(files: 1, locked: true), allMissing: true, insideStack: false)
            == [.lock(true), .remove])
    }

    @Test func fileInsideAStackHasNoLockOrRename() {
        #expect(ShelfMenuItem.items(for: entry(files: 1), allMissing: false, insideStack: true) == [
            .open, .openWith, .quickLook, .showInFinder, .separator, .share, .copy, .separator, .remove
        ])
    }

    @Test func lockTitleFollowsState() {
        #expect(ShelfMenuItem.lock(false).title == "Lock on Shelf")
        #expect(ShelfMenuItem.lock(true).title == "Unlock")
        #expect(ShelfMenuItem.remove.title == "Remove from Shelf")
    }
}
