import Testing
import DeskhandCore

@Suite struct SwitcherListTests {
    private let settings = SwitcherSettings()

    private func window(
        _ id: UInt32, _ bundle: String, desktop: String = "1", visible: Bool = true, onScreen: Bool = true,
        minimized: Bool = false, hidden: Bool = false, tabs: Int = 1, screen: UInt32? = 1
    ) -> SwitcherWindow {
        SwitcherWindow(
            id: id, pid: Int32(id), bundleID: bundle, appName: bundle.capitalized, title: "w\(id)",
            desktop: desktop, desktopVisible: visible, isOnScreen: onScreen, isMinimized: minimized,
            appHidden: hidden, tabCount: tabs, screenID: screen)
    }

    private func windowless(_ bundle: String) -> SwitcherWindow {
        SwitcherWindow.windowlessApp(pid: 99, bundleID: bundle, appName: bundle.capitalized)
    }

    private func context(mru: [UInt32] = [], active: String? = nil, pointer: UInt32? = 1) -> SwitcherContext {
        SwitcherContext(activeBundleID: active, pointerScreenID: pointer, activeWindowScreenID: 1, mru: mru,
                        appActivationOrder: [])
    }

    private func build(_ windows: [SwitcherWindow], _ shortcut: SwitcherShortcut,
                       settings: SwitcherSettings? = nil, context: SwitcherContext? = nil) -> [UInt32] {
        SwitcherList.build(windows, shortcut: shortcut, settings: settings ?? self.settings,
                           context: context ?? self.context()).map(\.id)
    }

    private var visible: SwitcherShortcut { SwitcherShortcut.defaults[0] }
    private var all: SwitcherShortcut { SwitcherShortcut.defaults[1] }
    private var activeApp: SwitcherShortcut { SwitcherShortcut.defaults[2] }

    @Test func visibleDesktopsOnly() {
        let windows = [window(1, "a"), window(2, "b", desktop: "2", visible: false, onScreen: false)]
        #expect(build(windows, visible) == [1])
    }

    @Test func allDesktopsKeepsBoth() {
        let windows = [window(1, "a"), window(2, "b", desktop: "2", visible: false, onScreen: false)]
        #expect(build(windows, all) == [1, 2])
    }

    @Test func activeAppOnly() {
        let windows = [window(1, "a"), window(2, "b"), window(3, "a"), windowless("c")]
        #expect(build(windows, activeApp, context: context(active: "a")) == [1, 3])
    }

    @Test func pointerScreenFilter() {
        var shortcut = visible
        shortcut.screens = .pointer
        let windows = [window(1, "a", screen: 1), window(2, "b", screen: 2)]
        #expect(build(windows, shortcut, context: context(pointer: 2)) == [2])
    }

    @Test func alwaysHideRule() {
        var settings = self.settings
        settings.appRules = [AppRule(bundleID: "a", name: "A", mode: .alwaysHide)]
        #expect(build([window(1, "a"), window(2, "b")], visible, settings: settings) == [2])
    }

    @Test func hideWhenNoWindowsDropsOnlyWindowlessRow() {
        var settings = self.settings
        settings.appRules = [AppRule(bundleID: "mail", name: "Mail", mode: .hideWhenNoWindows)]
        #expect(build([window(1, "mail"), windowless("mail"), windowless("music")], visible, settings: settings)
            == [1, SwitcherWindow.windowlessApp(pid: 99, bundleID: "music", appName: "").id])
    }

    @Test func windowlessShownLastWhenAllowed() {
        let music = windowless("music")
        #expect(build([music, window(1, "a")], visible) == [1, music.id])
        var settings = self.settings
        settings.showWindowlessApps = false
        #expect(build([music, window(1, "a")], visible, settings: settings) == [1])
    }

    @Test func minimizedAtEndAndHidden() {
        let windows = [window(1, "a", minimized: true), window(2, "b"), window(3, "c", hidden: true)]
        #expect(build(windows, visible, context: context(mru: [1, 2, 3])) == [2, 1, 3])
        var shortcut = visible
        shortcut.minimized = .hide
        shortcut.hiddenApps = .inOrder
        #expect(build(windows, shortcut, context: context(mru: [3, 1, 2])) == [3, 2])
    }

    @Test func foldTabsCollapsesGhosttyTabs() {
        let windows = [
            window(1, "ghostty", tabs: 3), window(2, "ghostty", onScreen: false), window(3, "ghostty", onScreen: false),
            window(4, "ghostty", onScreen: false), window(5, "zed")
        ]
        let rows = SwitcherList.build(windows, shortcut: visible, settings: settings, context: context())
        #expect(rows.map(\.id) == [1, 4, 5])
        #expect(rows.first?.tabCount == 3)
        var noFold = visible
        noFold.foldTabs = false
        #expect(build(windows, noFold).count == 5)
    }

    /// The same window reported twice (two sources, two app processes) must be one row: the panel identifies
    /// rows by window id, and a duplicate made it draw the wrong windows.
    @Test func duplicateWindowIdsBecomeOneRow() {
        let windows = [window(1, "geforce"), window(2, "t3", minimized: true), window(2, "t3", minimized: true)]
        #expect(build(windows, visible) == [1, 2])
    }

    @Test func recentOrderUsesMRUThenSource() {
        let windows = [window(1, "a"), window(2, "b"), window(3, "c"), window(4, "d")]
        #expect(build(windows, visible, context: context(mru: [3, 1])) == [3, 1, 2, 4])
    }

    @Test func byAppAndByDesktop() {
        let windows = [window(1, "zed", desktop: "2"), window(2, "arc", desktop: "3"), window(3, "mail", desktop: "1")]
        var byApp = all
        byApp.order = .byApp
        #expect(build(windows, byApp) == [2, 3, 1])
        var byDesktop = all
        byDesktop.order = .byDesktop
        #expect(build(windows, byDesktop) == [3, 1, 2])
    }
}
