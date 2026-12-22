import AppKit
import SwiftUI
import Testing
@testable import DeskhandApp
import DeskhandCore

/// The panel keeps its size when its last item leaves, so it never jumps before it slides away.
@MainActor @Suite final class ShelfPanelSizeTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("ShelfPanelSizeTests-\(UUID().uuidString)", isDirectory: true)

    deinit { try? FileManager.default.removeItem(at: root) }

    private func makeModel(items: Int) throws -> ShelfModel {
        let store = ShelfStore(directory: root.appendingPathComponent("storage-\(items)"))
        let model = ShelfModel(store: store, importer: DropImporter(itemsDirectory: store.itemsDirectory))
        let folder = root.appendingPathComponent("files-\(items)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for index in 0..<items {
            let url = folder.appendingPathComponent("file-\(index).txt")
            try Data().write(to: url)
            model.add(urls: [url])
        }
        return model
    }

    private func size(items: Int, layout: ShelfPresentation.Layout, style: ShelfItemStyle) throws -> CGSize {
        let model = try makeModel(items: items)
        #expect(model.contents.entries.count == items)
        let presentation = ShelfPresentation()
        presentation.layout = layout
        presentation.itemStyle = style
        presentation.shown = true
        let hosting = NSHostingController(rootView: ShelfPanelView(
            model: model, presentation: presentation, dropState: ShelfDropState(), menu: { _ in nil }))
        // The size the window follows (see `ShelfPanelController.makePanel`).
        hosting.sizingOptions = [.preferredContentSize]
        hosting.view.layoutSubtreeIfNeeded()
        return hosting.preferredContentSize
    }

    @Test(arguments: [
        (ShelfPresentation.Layout.floating, ShelfItemStyle.tiles),
        (.floating, .list),
        (.edge(.right), .tiles),
        (.edge(.left), .list),
        (.edge(.bottom), .tiles),
        (.edge(.bottom), .list),
    ])
    func emptyShelfIsAsLargeAsOneItem(layout: ShelfPresentation.Layout, style: ShelfItemStyle) throws {
        let empty = try size(items: 0, layout: layout, style: style)
        #expect(empty == (try size(items: 1, layout: layout, style: style)))
        #expect(empty == (try size(items: 2, layout: layout, style: style)))
    }

    /// The bottom-edge row has room for three tiles, then grows a tile at a time up to six.
    @Test func bottomRowHasRoomForThreeTiles() throws {
        let three = try size(items: 3, layout: .edge(.bottom), style: .tiles).width
        #expect(try size(items: 0, layout: .edge(.bottom), style: .tiles).width == three)
        #expect(try size(items: 4, layout: .edge(.bottom), style: .tiles).width
            == three + ShelfLayout.tileWidth + ShelfLayout.spacing)
    }
}
