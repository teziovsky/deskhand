import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite struct FocusPlanTests {
    private func row(visible: Bool = true, minimized: Bool = false, windowless: Bool = false,
                     onScreen: Bool = true) -> SwitcherWindow {
        windowless
            ? .windowlessApp(pid: 1, bundleID: "a", appName: "A")
            : SwitcherWindow(id: 5, pid: 1, bundleID: "a", appName: "A", title: "", desktop: "L1",
                             desktopVisible: visible, isOnScreen: onScreen, isMinimized: minimized)
    }

    /// An app shown without windows may have them minimized or on another Space: reopen it as the Dock does.
    @Test func windowlessRowReopensTheApp() {
        #expect(FocusPlan.plan(row(windowless: true), usesAeroSpace: true) == .reopen)
    }

    /// A window AX cannot reach (behind a full-screen app, on another Space) falls back to reopening the app.
    @Test func visibleWindowTriesDirectThenReopen() {
        #expect(FocusPlan.plan(row(), usesAeroSpace: true) == .directElseReopen)
        #expect(FocusPlan.plan(row(visible: false), usesAeroSpace: false) == .directElseReopen)
    }

    /// A minimized window, or one not on screen (behind a full-screen app's Space), is raised and then its app
    /// reopened, so macOS switches to the Space where it now is.
    @Test func minimizedOrHiddenWindowIsRaisedThenReopened() {
        #expect(FocusPlan.plan(row(visible: false, minimized: true, onScreen: false), usesAeroSpace: true)
            == .raiseThenReopen)
        #expect(FocusPlan.plan(row(onScreen: false), usesAeroSpace: true) == .raiseThenReopen)
    }

    @Test func otherWorkspaceUsesTheAeroSpaceCommand() {
        #expect(FocusPlan.plan(row(visible: false), usesAeroSpace: true) == .aerospaceCommand)
    }
}

@Suite struct MinimizedWindowsTests {
    private let app = RunningApp(pid: 7, bundleID: "com.t3tools.t3code", name: "T3 Code", isHidden: false)

    /// AeroSpace does not list minimized windows; Accessibility does. They become ordinary minimized rows.
    @Test func minimizedStandardWindowsBecomeRows() {
        let rows = WindowCatalog.minimizedRows(app: app, axWindows: [
            .init(id: 22493, title: "project", isStandard: true, isMinimized: true),
            .init(id: 22494, title: "open", isStandard: true, isMinimized: false),
            .init(id: 22495, title: "panel", isStandard: false, isMinimized: true)
        ])
        #expect(rows.map(\.id) == [22493])
        #expect(rows.first?.isMinimized == true)
        #expect(rows.first?.desktopVisible == true)
        #expect(rows.first?.isOnScreen == false)
        #expect(rows.first?.appName == "T3 Code")
        #expect(rows.first?.pid == 7)
        #expect(rows.first?.title == "project")
    }
}

@Suite struct PanelWindowsTests {
    private func row(_ id: UInt32) -> SwitcherWindow {
        SwitcherWindow(id: id, pid: 7, bundleID: "bot", appName: "Bot", title: "Bot", desktop: "C1",
                       desktopVisible: true, isOnScreen: true)
    }

    /// AeroSpace lists an app's floating panels (a notch island, an edge handle) as windows: they are not rows.
    @Test func floatingPanelsAreLeftOut() {
        let rows = WindowCatalog.withoutPanels([row(1), row(2), row(3)], subroles: [
            1: "AXStandardWindow", 2: "AXFloatingWindow", 3: "AXSystemFloatingWindow"
        ])
        #expect(rows.map(\.id) == [1])
    }

    /// Dialogs stay, and so does a window Accessibility says nothing about (a slow app, another Space).
    @Test func dialogsAndUnknownWindowsStay() {
        let rows = WindowCatalog.withoutPanels([row(1), row(2), row(3)], subroles: [
            1: "AXDialog", 2: "AXUnknown"
        ])
        #expect(rows.map(\.id) == [1, 2, 3])
    }

    /// With only panels listed the app has no rows, so its minimized windows are looked up.
    @Test func appWithOnlyPanelsHasNoRows() {
        #expect(WindowCatalog.withoutPanels([row(2)], subroles: [2: "AXFloatingWindow"]).isEmpty)
    }
}
