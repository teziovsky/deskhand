import Testing
import DeskhandCore

@Suite struct SwitcherSearchTests {
    private func window(_ id: UInt32, _ app: String, _ title: String = "") -> SwitcherWindow {
        SwitcherWindow(id: id, pid: 1, bundleID: app, appName: app, title: title)
    }

    @Test func prefixBeatsInitialsBeatsSubstring() throws {
        let prefix = try #require(SwitcherSearch.score(query: "gh", appName: "Ghostty", title: ""))
        let initials = try #require(SwitcherSearch.score(query: "gh", appName: "GitHub Desktop", title: ""))
        let substring = try #require(SwitcherSearch.score(query: "gh", appName: "Nightly", title: ""))
        #expect(prefix > initials)
        #expect(initials > substring)
    }

    @Test func initialsMatch() {
        #expect(SwitcherSearch.score(query: "gd", appName: "GitHub Desktop", title: "") != nil)
        #expect(SwitcherSearch.score(query: "gh", appName: "GitHub Desktop", title: "") != nil)
    }

    @Test func titleWordStartMatches() {
        #expect(SwitcherSearch.score(query: "app", appName: "Zed", title: "AppDelegate.swift") != nil)
    }

    @Test func diacriticsIgnored() {
        #expect(SwitcherSearch.score(query: "zolw", appName: "Notes", title: "Żółw") != nil)
    }

    @Test func noMatchIsNil() {
        #expect(SwitcherSearch.score(query: "xyz", appName: "Safari", title: "Apple") == nil)
    }

    @Test func filterKeepsOrderForTies() {
        let rows = [window(1, "Slack", "general"), window(2, "Safari", "Slack status"), window(3, "Slack", "random")]
        #expect(SwitcherSearch.filter(rows, query: "sla").map(\.id) == [1, 3, 2])
        #expect(SwitcherSearch.filter(rows, query: "").map(\.id) == [1, 2, 3])
    }

    @Test func moveWraps() {
        var selection = SwitcherSelection(count: 3, start: 0)
        selection.move(-1, count: 3)
        #expect(selection.index == 2)
        selection.move(2, count: 3)
        #expect(selection.index == 1)
    }

    @Test func moveRowClamps() {
        var selection = SwitcherSelection(count: 10, start: 1)
        selection.moveRow(1, columns: 4, count: 10)
        #expect(selection.index == 5)
        selection.moveRow(1, columns: 4, count: 10)
        #expect(selection.index == 9)
        selection.moveRow(-5, columns: 4, count: 10)
        #expect(selection.index == 0)
    }

    @Test func clampAfterRemoval() {
        var selection = SwitcherSelection(count: 5, start: 4)
        selection.clamp(count: 3)
        #expect(selection.index == 2)
        selection.clamp(count: 0)
        #expect(selection.index == 0)
    }
}
