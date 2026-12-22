import AppKit
import Testing
@testable import DeskhandApp

@MainActor @Suite struct EditMenuTests {
    /// Text fields get ⌘A/⌘C/⌘V/⌘X/⌘Z only through the app's main menu; a menu bar app has none unless made.
    @Test func editMenuHasTheStandardShortcuts() throws {
        let menu = MainMenu.make()
        let edit = try #require(menu.items.first { $0.submenu?.title == "Edit" }?.submenu)
        var shortcuts: [String: String] = [:]
        for item in edit.items {
            if let action = item.action { shortcuts[NSStringFromSelector(action)] = item.keyEquivalent }
        }
        #expect(shortcuts["undo:"] == "z")
        #expect(shortcuts["redo:"] == "Z")
        #expect(shortcuts["cut:"] == "x")
        #expect(shortcuts["copy:"] == "c")
        #expect(shortcuts["paste:"] == "v")
        #expect(shortcuts["selectAll:"] == "a")
    }

    @Test func checkForUpdatesIsThereOnlyWhenTheAppUpdatesItself() {
        func appMenu(_ menu: NSMenu) -> [String] { menu.items.first?.submenu?.items.map(\.title) ?? [] }
        #expect(appMenu(MainMenu.make()) == ["Quit Deskhand"])
        #expect(appMenu(MainMenu.make(updates: true)) == ["Check for Updates…", "", "Quit Deskhand"])
    }
}
