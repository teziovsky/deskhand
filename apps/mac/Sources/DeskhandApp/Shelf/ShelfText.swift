import Foundation
import DeskhandCore

/// Sizes of the shelf grid. Tiles have a fixed height so the panel height can be computed.
enum ShelfLayout {
    static let columns = 3
    static let tileWidth: CGFloat = 92
    static let tileHeight: CGFloat = 112
    static let spacing: CGFloat = 8
    static let rowSpacing: CGFloat = 14
    static let maxVisibleRows = 4

    /// Tiles shown side by side in the bottom-edge shelf before it scrolls.
    static let maxVisibleInRow = 6

    static func rows(forCount count: Int, columns: Int = columns) -> Int {
        max(1, (count + columns - 1) / columns)
    }

    static func scrolls(forCount count: Int, columns: Int = columns) -> Bool {
        rows(forCount: count, columns: columns) > maxVisibleRows
    }

    /// Room for at least this many items, even when the shelf is empty.
    static let minVisibleItems = 3

    static func gridHeight(forCount count: Int, columns: Int = columns) -> CGFloat {
        let rows = max(rows(forCount: count, columns: columns), self.rows(forCount: minVisibleItems, columns: columns))
        let visible = CGFloat(min(rows, maxVisibleRows))
        return visible * tileHeight + (visible - 1) * rowSpacing
    }

    // MARK: List

    static let listRowHeight: CGFloat = 44
    static let listSpacing: CGFloat = 2
    static let maxVisibleListRows = 8
    /// The list's width at a side edge (floating, it takes the panel's 320 pt).
    static let listSideWidth: CGFloat = 300

    static func listScrolls(forCount count: Int) -> Bool { count > maxVisibleListRows }

    static func listHeight(forCount count: Int) -> CGFloat {
        let visible = CGFloat(min(max(count, minVisibleItems), maxVisibleListRows))
        return visible * listRowHeight + (visible - 1) * listSpacing
    }

    /// Width of the one-row grid of the bottom-edge shelf: room for three tiles, even when empty.
    static func rowWidth(forCount count: Int) -> CGFloat {
        let visible = CGFloat(min(max(count, minVisibleItems), maxVisibleInRow))
        return visible * tileWidth + (visible - 1) * spacing
    }
}

/// Shelf texts that depend on numbers or on the entry.
enum ShelfText {
    static func itemCount(_ count: Int, bundle: Bundle = .module, locale: Locale = .current) -> String {
        String(localized: "\(count) items", bundle: bundle, locale: locale)
    }

    static func fileCount(_ count: Int, bundle: Bundle = .module, locale: Locale = .current) -> String {
        String(localized: "\(count) files", bundle: bundle, locale: locale)
    }

    /// The stack's own name, else its first file's name ("a.pdf and 2 more" for a stack).
    static func title(for entry: ShelfEntry, bundle: Bundle = .module) -> String {
        if let title = entry.title { return title }
        let first = entry.files.first.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? ""
        guard entry.isStack else { return first }
        return String(localized: "\(first) and \(entry.files.count - 1) more", bundle: bundle)
    }
}
