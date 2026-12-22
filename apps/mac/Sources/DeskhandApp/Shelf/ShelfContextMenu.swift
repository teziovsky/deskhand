import AppKit
import DeskhandCore

/// The right-click menu of a tile, in the order of the `ShelfStacks` mockup.
enum ShelfMenuItem: Equatable {
    case open, openWith, quickLook, showInFinder, expandStack, splitStack, rename, share, copy, remove, separator
    /// Shows "Unlock" when the entry is locked.
    case lock(Bool)

    static func items(for entry: ShelfEntry, allMissing: Bool, insideStack: Bool) -> [ShelfMenuItem] {
        if allMissing { return insideStack ? [.remove] : [.lock(entry.locked), .remove] }
        var items: [ShelfMenuItem] = [.open, .openWith, .quickLook, .showInFinder, .separator]
        if insideStack {
            items += [.share, .copy, .separator, .remove]
            return items
        }
        if entry.isStack { items += [.expandStack, .splitStack] }
        items += [.rename, .share, .copy, .separator, .lock(entry.locked), .remove]
        return items
    }

    var title: String {
        switch self {
        case .open: String(localized: "Open", bundle: .module)
        case .openWith: String(localized: "Open With", bundle: .module)
        case .quickLook: String(localized: "Quick Look", bundle: .module)
        case .showInFinder: String(localized: "Show in Finder", bundle: .module)
        case .expandStack: String(localized: "Expand Stack", bundle: .module)
        case .splitStack: String(localized: "Split Stack", bundle: .module)
        case .rename: String(localized: "Rename…", bundle: .module)
        case .share: String(localized: "Share", bundle: .module)
        case .copy: String(localized: "Copy", bundle: .module)
        case .lock(let locked):
            if locked {
                String(localized: "Unlock", bundle: .module)
            } else {
                String(localized: "Lock on Shelf", bundle: .module)
            }
        case .remove: String(localized: "Remove from Shelf", bundle: .module)
        case .separator: ""
        }
    }
}

/// Builds the NSMenu for a tile and performs its actions on the current selection.
final class ShelfContextMenu: NSObject {
    private let model: ShelfModel
    private let quickLook: () -> Void

    init(model: ShelfModel, quickLook: @escaping () -> Void) {
        self.model = model
        self.quickLook = quickLook
    }

    func menu(for tile: UUID) -> NSMenu? {
        let insideStack = model.contents.entry(tile) == nil
        guard let entry = model.contents.entry(tile) ?? fileEntry(tile) else { return nil }
        let allMissing = entry.files.allSatisfy { model.missing.contains($0.id) }
        let menu = NSMenu()
        for item in ShelfMenuItem.items(for: entry, allMissing: allMissing, insideStack: insideStack) {
            menu.addItem(menuItem(item, tile: tile))
        }
        return menu
    }

    private func fileEntry(_ fileID: UUID) -> ShelfEntry? {
        for entry in model.contents.entries {
            if let file = entry.files.first(where: { $0.id == fileID }) {
                return ShelfEntry(id: file.id, files: [file], locked: entry.locked)
            }
        }
        return nil
    }

    private func menuItem(_ item: ShelfMenuItem, tile: UUID) -> NSMenuItem {
        switch item {
        case .separator:
            return .separator()
        case .openWith:
            let menuItem = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
            menuItem.submenu = openWithMenu()
            return menuItem
        case .share:
            let picker = NSSharingServicePicker(items: model.urls(forTiles: model.selection))
            let menuItem = picker.standardShareMenuItem
            menuItem.title = item.title
            return menuItem
        default:
            let menuItem = NSMenuItem(title: item.title, action: #selector(performMenuAction(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = Action(item: item, tile: tile)
            switch item {
            case .quickLook: menuItem.keyEquivalent = " "; menuItem.keyEquivalentModifierMask = []
            case .showInFinder: menuItem.keyEquivalent = "\r"; menuItem.keyEquivalentModifierMask = .command
            case .remove: menuItem.keyEquivalent = "\u{8}"; menuItem.keyEquivalentModifierMask = []
            default: break
            }
            return menuItem
        }
    }

    /// Apps that can open the first selected file, the default one first.
    private func openWithMenu() -> NSMenu {
        let menu = NSMenu()
        guard let url = model.urls(forTiles: model.selection).first else { return menu }
        let workspace = NSWorkspace.shared
        let defaultApp = workspace.urlForApplication(toOpen: url)
        let others = workspace.urlsForApplications(toOpen: url)
            .filter { $0 != defaultApp }
            .sorted { $0.deletingPathExtension().lastPathComponent < $1.deletingPathExtension().lastPathComponent }
        for app in [defaultApp].compactMap(\.self) + others {
            let item = NSMenuItem(
                title: FileManager.default.displayName(atPath: app.path), action: #selector(openWith(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = app
            item.image = workspace.icon(forFile: app.path)
            item.image?.size = NSSize(width: 16, height: 16)
            menu.addItem(item)
            if app == defaultApp && !others.isEmpty { menu.addItem(.separator()) }
        }
        return menu
    }

    private struct Action {
        let item: ShelfMenuItem
        let tile: UUID
    }

    @objc private func performMenuAction(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? Action else { return }
        let selection = model.selection
        switch action.item {
        case .open: model.open(selection)
        case .quickLook: quickLook()
        case .showInFinder: model.reveal(selection)
        case .expandStack: model.expand(action.tile)
        case .splitStack: model.split(action.tile)
        case .rename: model.startRenaming(action.tile)
        case .copy:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects(model.urls(forTiles: selection).map { $0 as NSURL })
        case .lock: model.toggleLock(action.tile)
        case .remove: model.removeSelection()
        case .openWith, .share, .separator: break
        }
    }

    @objc private func openWith(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(
            model.urls(forTiles: model.selection), withApplicationAt: app,
            configuration: NSWorkspace.OpenConfiguration())
    }
}
