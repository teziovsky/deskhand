import AppKit
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor
final class StatusMenuTests {
    private var shelfShown = 0
    private var dropped: [NSPasteboard] = []
    private lazy var controller = StatusItemController(
        openSettings: {}, grantAccess: {}, showShelf: { [unowned self] in shelfShown += 1 },
        dropOnIcon: { [unowned self] in
            dropped.append($0)
            return true
        })

    @Test func menuWithoutPermissionStartsWithGrantItem() {
        controller.update(needsAttention: true)
        #expect(controller.menuTitles == [
            "Grant Accessibility…", "-", "Show Shelf", "-", "Settings…", "Quit Deskhand"
        ])
        #expect(controller.attentionDotIsVisible)
    }

    @Test func menuWithPermission() {
        controller.update(needsAttention: false)
        // Mockup `MenuV2`: Show Shelf, then the app's own items; no Shelf header.
        #expect(controller.menuTitles == ["Show Shelf", "-", "Settings…", "Quit Deskhand"])
        #expect(!controller.attentionDotIsVisible)
    }

    @Test func aNewVersionIsOfferedAboveSettings() {
        var installs = 0
        controller.update(needsAttention: false)
        controller.availableUpdate = { "1.1.0" }
        controller.showUpdate = { installs += 1 }
        controller.update(needsAttention: false)
        #expect(controller.menuTitles == ["Show Shelf", "-", "Update to 1.1.0…", "Settings…", "Quit Deskhand"])
        controller.performMenuItem(titled: "Update to 1.1.0…")
        #expect(installs == 1)
    }

    @Test func keyEquivalents() {
        controller.update(needsAttention: false)
        #expect(controller.menuKeyEquivalents == ["", ",", "q"])
    }

    @Test func showShelfItemShowsTheShelf() {
        controller.update(needsAttention: false)
        controller.performMenuItem(titled: "Show Shelf")
        #expect(shelfShown == 1)
    }

    @Test func dropOnTheIconAddsToTheShelf() throws {
        let pasteboard = NSPasteboard(name: .init("StatusMenuTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL])
        let target = try #require(controller.dropTarget)
        #expect(target.registeredDraggedTypes.contains(.fileURL))
        #expect(target.accept(pasteboard))
        #expect(dropped.count == 1)
    }

    @Test func displaysSectionComesFirst() {
        controller.displayItems = { [NSMenuItem(title: "Built-in Display", action: nil, keyEquivalent: "")] }
        controller.update(needsAttention: false)
        #expect(controller.menuTitles == ["Built-in Display", "-", "Show Shelf", "-", "Settings…",
            "Quit Deskhand"])
    }

    @Test func showShelfShowsTheRecordedShortcut() {
        controller.shelfShortcut = { KeyCombo(keyCode: 1, modifiers: KeyCombo.control | KeyCombo.option) }
        controller.update(needsAttention: false)
        let item = controller.menuItem(titled: "Show Shelf")
        #expect(item?.keyEquivalent == "s")
        #expect(item?.keyEquivalentModifierMask == [.control, .option])
    }

    @Test func nativeItemsHaveIcons() {
        controller.update(needsAttention: true)
        for title in ["Grant Accessibility…", "Show Shelf", "Settings…", "Quit Deskhand"] {
            #expect(controller.menuItem(titled: title)?.image != nil, "\(title)")
        }
    }
}

extension StatusMenuTests {
    @Test func menuHidesShelfWhenOff() {
        controller.showsShelf = { false }
        controller.update(needsAttention: false)
        #expect(controller.menuTitles == ["Settings…", "Quit Deskhand"])
    }
}
