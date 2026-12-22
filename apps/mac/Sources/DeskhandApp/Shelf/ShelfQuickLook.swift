import AppKit
import Quartz

/// Feeds the selected shelf files to the system Quick Look panel (Space).
final class ShelfQuickLook: NSObject, QLPreviewPanelDataSource {
    private let model: ShelfModel
    private var urls: [URL] = []

    init(model: ShelfModel) {
        self.model = model
    }

    /// Shows the selection, or closes the previewer when it is already open.
    func toggle() {
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible {
            QLPreviewPanel.shared().orderOut(nil)
            return
        }
        urls = model.urls(forTiles: model.selection)
        guard !urls.isEmpty else { return }
        QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
    }

    func begin(_ panel: QLPreviewPanel) {
        urls = model.urls(forTiles: model.selection)
        panel.dataSource = self
        panel.reloadData()
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        urls[index] as NSURL
    }
}
