import AppKit
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite struct ShelfServiceProviderTests {
    private let model: ShelfModel = {
        let store = ShelfStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("ShelfService-\(UUID().uuidString)"))
        return ShelfModel(store: store, importer: DropImporter(itemsDirectory: store.itemsDirectory))
    }()
    private let pasteboard = NSPasteboard(name: .init("ShelfService-\(UUID().uuidString)"))

    private func callService(_ provider: ShelfServiceProvider) -> NSString? {
        var error: NSString?
        withUnsafeMutablePointer(to: &error) { pointer in
            provider.addFilesToShelf(pasteboard, userData: nil, error: AutoreleasingUnsafeMutablePointer(pointer))
        }
        return error
    }

    @Test func serviceAddsFilesAndShowsPanel() {
        var shown = 0
        model.onAdded = { shown += 1 }
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL,
            URL(fileURLWithPath: "/etc/shells") as NSURL])
        let error = callService(ShelfServiceProvider(model: model))
        #expect(error == nil)
        #expect(model.contents.entries.count == 1)
        #expect(model.contents.entries.first?.files.count == 2)
        #expect(shown == 1)
    }

    @Test func emptyPasteboardSetsError() {
        pasteboard.clearContents()
        let error = callService(ShelfServiceProvider(model: model))
        #expect(error != nil)
        #expect(model.isEmpty)
    }
}

extension ShelfServiceProviderTests {
    @Test func serviceRefusesWhenShelfOff() {
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL])
        let error = callService(ShelfServiceProvider(model: model, isEnabled: { false }))
        #expect(error != nil)
        #expect(model.isEmpty)
    }
}
