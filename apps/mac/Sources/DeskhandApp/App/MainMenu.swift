import AppKit

/// A menu bar app has no main menu, and without one text fields do not get ⌘A, ⌘C, ⌘V, ⌘X or ⌘Z (macOS routes
/// them through the Edit menu). The menu is never shown while the app is menu bar only; while the settings
/// window makes it a regular app it is the app's real menu.
enum MainMenu {
    /// `updates`: with "Check for Updates…", which Sparkle's question points to.
    static func make(updates: Bool = false) -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Deskhand")
        if updates {
            appMenu.addItem(withTitle: String(localized: "Check for Updates…", bundle: .module),
                            action: #selector(AppDelegate.checkForUpdates(_:)), keyEquivalent: "")
            appMenu.addItem(.separator())
        }
        appMenu.addItem(withTitle: String(localized: "Quit Deskhand", bundle: .module),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        let items: [(String, Selector, String)] = [
            (String(localized: "Undo", bundle: .module), Selector(("undo:")), "z"),
            (String(localized: "Redo", bundle: .module), Selector(("redo:")), "Z"),
            (String(localized: "Cut", bundle: .module), #selector(NSText.cut(_:)), "x"),
            (String(localized: "Copy", bundle: .module), #selector(NSText.copy(_:)), "c"),
            (String(localized: "Paste", bundle: .module), #selector(NSText.paste(_:)), "v"),
            (String(localized: "Select All", bundle: .module), #selector(NSText.selectAll(_:)), "a")
        ]
        for (title, action, key) in items {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }
}
