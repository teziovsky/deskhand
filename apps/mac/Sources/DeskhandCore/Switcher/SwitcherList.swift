import Foundation

/// The rows one switcher shortcut shows: filtered, with native tabs folded, in order.
public enum SwitcherList {
    public static func build(
        _ windows: [SwitcherWindow], shortcut: SwitcherShortcut, settings: SwitcherSettings, context: SwitcherContext
    ) -> [SwitcherWindow] {
        var seen = Set<UInt32>()
        // One row per window id (a window can be reported twice); the panel identifies rows by it.
        var rows = windows.filter { seen.insert($0.id).inserted }
            .filter { keep($0, shortcut: shortcut, settings: settings, context: context) }
        if shortcut.foldTabs { rows = foldTabs(rows) }
        return order(rows, shortcut: shortcut, context: context)
    }

    private static func keep(
        _ window: SwitcherWindow, shortcut: SwitcherShortcut, settings: SwitcherSettings, context: SwitcherContext
    ) -> Bool {
        let rule = settings.appRules.first { $0.bundleID == window.bundleID }?.mode
        if rule == .alwaysHide { return false }
        if window.isWindowlessApp {
            return shortcut.apps == .all && settings.showWindowlessApps && rule != .hideWhenNoWindows
        }
        if shortcut.desktops == .visible, !window.desktopVisible { return false }
        if shortcut.apps == .activeApp, window.bundleID != context.activeBundleID { return false }
        switch shortcut.screens {
        case .all: break
        case .pointer: if let screen = window.screenID, screen != context.pointerScreenID { return false }
        case .activeWindow: if let screen = window.screenID, screen != context.activeWindowScreenID { return false }
        }
        if window.isMinimized, shortcut.minimized == .hide { return false }
        if window.appHidden, shortcut.hiddenApps == .hide { return false }
        return true
    }

    /// Port of `collapseTabs` (ws_switcher.lua): a window showing N tabs stands for N - 1 off-screen windows of
    /// the same app, which are the other tabs; those are dropped.
    static func foldTabs(_ rows: [SwitcherWindow]) -> [SwitcherWindow] {
        var spare: [String: Int] = [:]
        for row in rows where row.isOnScreen && row.tabCount > 1 {
            spare[row.bundleID, default: 0] += row.tabCount - 1
        }
        return rows.filter { row in
            guard !row.isOnScreen, !row.isWindowlessApp, let left = spare[row.bundleID], left > 0 else { return true }
            spare[row.bundleID] = left - 1
            return false
        }
    }

    private static func order(
        _ rows: [SwitcherWindow], shortcut: SwitcherShortcut, context: SwitcherContext
    ) -> [SwitcherWindow] {
        let rank = Dictionary(context.mru.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let source = Dictionary(rows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        func recent(_ lhs: SwitcherWindow, _ rhs: SwitcherWindow) -> Bool {
            let left = rank[lhs.id] ?? Int.max, right = rank[rhs.id] ?? Int.max
            if left != right { return left < right }
            return source[lhs.id, default: 0] < source[rhs.id, default: 0]
        }
        func before(_ lhs: SwitcherWindow, _ rhs: SwitcherWindow) -> Bool {
            switch shortcut.order {
            case .recent:
                break
            case .byApp:
                let compared = lhs.appName.localizedStandardCompare(rhs.appName)
                if compared != .orderedSame { return compared == .orderedAscending }
            case .byDesktop:
                if lhs.desktop != rhs.desktop {
                    guard let left = lhs.desktop else { return false }
                    guard let right = rhs.desktop else { return true }
                    return left.localizedStandardCompare(right) == .orderedAscending
                }
            }
            return recent(lhs, rhs)
        }
        let atEnd = { (row: SwitcherWindow) in
            (row.isMinimized && shortcut.minimized == .atEnd) || (row.appHidden && shortcut.hiddenApps == .atEnd)
        }
        let windowless = rows.filter(\.isWindowlessApp)
        let windows = rows.filter { !$0.isWindowlessApp }
        let apps = Dictionary(
            context.appActivationOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return windows.filter { !atEnd($0) }.sorted(by: before)
            + windows.filter(atEnd).sorted(by: before)
            + windowless.sorted { (apps[$0.bundleID] ?? Int.max) < (apps[$1.bundleID] ?? Int.max) }
    }
}
