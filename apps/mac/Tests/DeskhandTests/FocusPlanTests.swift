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
