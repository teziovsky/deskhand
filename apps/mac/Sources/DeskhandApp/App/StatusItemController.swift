import AppKit
import DeskhandCore

final class StatusItemController: NSObject, NSMenuDelegate {
    /// The Displays section, rebuilt each time the menu opens (displays come and go).
    var displayItems: () -> [NSMenuItem] = { [] }
    /// Shown next to Show Shelf (the recorded show/hide shortcut).
    var shelfShortcut: () -> KeyCombo? = { nil }
    /// False while the Shelf module is off.
    var showsShelf: () -> Bool = { true }
    /// The Arrange section: layouts while the Layouts module runs.
    var layouts: () -> [WindowLayout] = { [] }
    var arrange: (UUID) -> Void = { _ in }
    /// A new version of the app, while one waits to be installed.
    var availableUpdate: () -> String? = { nil }
    var showUpdate: () -> Void = {}
    private var needsAttention = false

    private let statusItem: NSStatusItem
    private let openSettings: () -> Void
    private let grantAccess: () -> Void
    private let showShelf: () -> Void
    /// Orange dot in place of the glyph's top-right tile; a separate view so the glyph stays a template image.
    private let dot = NSView()

    /// Shows the orange attention dot (e.g. while Accessibility is missing).
    var showsAttentionDot = false {
        didSet {
            dot.isHidden = !showsAttentionDot
            statusItem.button?.image = MenuBarGlyph.image(attention: showsAttentionDot)
        }
    }

    var attentionDotIsVisible: Bool { !dot.isHidden }

    /// The image in the menu bar (tests).
    var icon: NSImage? { statusItem.button?.image }

    /// Files dropped on the icon go to the shelf (tests reach it here).
    private(set) var dropTarget: StatusItemDropTarget?

    init(
        openSettings: @escaping () -> Void, grantAccess: @escaping () -> Void, showShelf: @escaping () -> Void,
        dropOnIcon: @escaping (NSPasteboard) -> Bool
    ) {
        self.openSettings = openSettings
        self.grantAccess = grantAccess
        self.showShelf = showShelf
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        statusItem.button?.image = MenuBarGlyph.image()
        installDot()
        installDropTarget(dropOnIcon)
        update(needsAttention: false)
    }

    /// While Accessibility is missing: the orange dot and a Grant Accessibility… item at the top.
    func update(needsAttention: Bool) {
        self.needsAttention = needsAttention
        showsAttentionDot = needsAttention
        let menu = buildMenu(needsAttention: needsAttention)
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let fresh = buildMenu(needsAttention: needsAttention)
        menu.removeAllItems()
        fresh.items.forEach { item in
            fresh.removeItem(item)
            menu.addItem(item)
        }
    }

    /// Item titles, "-" for separators (tests).
    var menuTitles: [String] {
        statusItem.menu?.items.map { $0.isSeparatorItem ? "-" : $0.title } ?? []
    }

    var menuKeyEquivalents: [String] {
        statusItem.menu?.items.filter { !$0.isSeparatorItem }.map(\.keyEquivalent) ?? []
    }

    /// The icon's frame on screen (AppKit coordinates).
    var iconScreenFrame: CGRect? { statusItem.button?.window?.frame }

    func menuItem(titled title: String) -> NSMenuItem? {
        statusItem.menu?.items.first { $0.title == title }
    }

    /// Runs a menu item's action as if the user chose it (tests).
    func performMenuItem(titled title: String) {
        guard let menu = statusItem.menu,
              let index = menu.items.firstIndex(where: { $0.title == title }) else { return }
        menu.performActionForItem(at: index)
    }

    private func installDropTarget(_ onDrop: @escaping (NSPasteboard) -> Bool) {
        guard let button = statusItem.button else { return }
        let target = StatusItemDropTarget(onDrop: onDrop)
        // The button has no size yet when the item is created: pin the target to it.
        target.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(target, positioned: .below, relativeTo: dot)
        NSLayoutConstraint.activate([
            target.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            target.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            target.topAnchor.constraint(equalTo: button.topAnchor),
            target.bottomAnchor.constraint(equalTo: button.bottomAnchor)
        ])
        dropTarget = target
    }

    private func installDot() {
        dot.wantsLayer = true
        dot.layer?.backgroundColor = NSColor.systemOrange.cgColor
        dot.layer?.cornerRadius = MenuBarGlyph.attentionDotSize / 2
        dot.isHidden = true
        guard let button = statusItem.button else { return }
        dot.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(dot)
        let center = MenuBarGlyph.attentionDotCenter
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: MenuBarGlyph.attentionDotSize),
            dot.heightAnchor.constraint(equalToConstant: MenuBarGlyph.attentionDotSize),
            // The 18 pt glyph is centred in the button.
            dot.centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: center.x - 9),
            dot.centerYAnchor.constraint(equalTo: button.centerYAnchor, constant: center.y - 9)
        ])
    }

    private func buildMenu(needsAttention: Bool) -> NSMenu {
        let menu = NSMenu()
        // Custom rows stretch to this width (mockup `MenuV2`).
        menu.minimumWidth = MenuMetrics.width
        if needsAttention {
            let grant = NSMenuItem(
                title: String(localized: "Grant Accessibility…", bundle: .module),
                action: #selector(grantAccessibility),
                keyEquivalent: ""
            )
            grant.target = self
            grant.setSymbol("hand.raised")
            menu.addItem(grant)
            menu.addItem(.separator())
        }
        let displays = displayItems()
        if !displays.isEmpty {
            displays.forEach(menu.addItem)
            menu.addItem(.separator())
        }
        addLayoutItems(to: menu)
        // Mockup `MenuV2`: Show Shelf with its shortcut, then the app's own items; every item has an icon.
        if showsShelf() { addShelfItem(to: menu) }
        if let version = availableUpdate() {
            let update = NSMenuItem(
                title: String(localized: "Update to \(version)…", bundle: .module),
                action: #selector(openUpdate),
                keyEquivalent: ""
            )
            update.target = self
            update.setSymbol("arrow.down.circle")
            menu.addItem(update)
        }
        let settings = NSMenuItem(
            title: String(localized: "Settings…", bundle: .module),
            action: #selector(openWindow),
            keyEquivalent: ","
        )
        settings.target = self
        settings.setSymbol("gearshape")
        menu.addItem(settings)
        let quit = NSMenuItem(
            title: String(localized: "Quit Deskhand", bundle: .module),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.setSymbol("power")
        menu.addItem(quit)
        return menu
    }

    private func addShelfItem(to menu: NSMenu) {
        let shelf = NSMenuItem(
            title: String(localized: "Show Shelf", bundle: .module),
            action: #selector(showShelfPanel),
            keyEquivalent: ""
        )
        shelf.target = self
        shelf.setSymbol("tray")
        if let shortcut = shelfShortcut()?.menuKeyEquivalent {
            shelf.keyEquivalent = shortcut.key
            shelf.keyEquivalentModifierMask = shortcut.modifiers
        }
        menu.addItem(shelf)
        menu.addItem(.separator())
    }

    private func addLayoutItems(to menu: NSMenu) {
        let layouts = layouts()
        guard !layouts.isEmpty else { return }
        menu.addItem(.sectionHeader(title: String(localized: "Arrange", bundle: .module)))
        for layout in layouts {
            let item = NSMenuItem(title: layout.name, action: #selector(arrangeLayout(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = layout.id
            item.setSymbol("rectangle.3.group")
            item.isEnabled = !layout.variants.isEmpty
            if let shortcut = layout.combo?.menuKeyEquivalent {
                item.keyEquivalent = shortcut.key
                item.keyEquivalentModifierMask = shortcut.modifiers
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
    }

    @objc private func openUpdate() {
        showUpdate()
    }

    @objc private func arrangeLayout(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { arrange(id) }
    }

    @objc private func openWindow() {
        openSettings()
    }

    @objc private func showShelfPanel() {
        showShelf()
    }

    @objc private func grantAccessibility() {
        grantAccess()
    }
}

extension KeyCombo {
    /// The shortcut as a menu item shows it; nil for keys a menu cannot display (arrows, Space, …).
    var menuKeyEquivalent: (key: String, modifiers: NSEvent.ModifierFlags)? {
        let name = KeyCombo.keyName(keyCode)
        let key: String
        if name.count == 1 {
            key = name.lowercased()
        } else if name.hasPrefix("F"), let number = Int(name.dropFirst()), (1...12).contains(number) {
            key = String(UnicodeScalar(NSF1FunctionKey + number - 1).map(Character.init) ?? " ")
        } else {
            return nil
        }
        var modifiers: NSEvent.ModifierFlags = []
        if hasModifier(KeyCombo.control) { modifiers.insert(.control) }
        if hasModifier(KeyCombo.option) { modifiers.insert(.option) }
        if hasModifier(KeyCombo.shift) { modifiers.insert(.shift) }
        if hasModifier(KeyCombo.command) { modifiers.insert(.command) }
        return (key, modifiers)
    }

    private func hasModifier(_ bit: UInt32) -> Bool { self.modifiers & bit != 0 }
}

extension NSMenuItem {
    /// An SF Symbol icon that stays visible: macOS 27 hides menu item symbols unless asked.
    func setSymbol(_ name: String) {
        image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        if #available(macOS 27, *) { preferredImageVisibility = .visible }
    }
}
