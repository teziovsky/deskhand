import Foundation
import Testing
import DeskhandCore

@Suite struct LayoutSettingsTests {
    @Test func missingLayoutsKeyGivesDefaults() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"general":{}}"#.utf8))
        #expect(settings.layouts == LayoutSettings())
        #expect(settings.layouts.enabled)
        #expect(settings.layouts.layouts.isEmpty)
    }

    @Test func zoneJSONShapes() throws {
        let zones: [Zone] = [.full, .left, .right, .keep, .frame(x: 0.1, y: 0.2, width: 0.5, height: 0.6)]
        let data = try JSONEncoder().encode(zones)
        let text = String(bytes: data, encoding: .utf8) ?? ""
        #expect(text.hasPrefix(#"["full","left","right","keep",{"frame":"#))
        #expect(try JSONDecoder().decode([Zone].self, from: data) == zones)
    }

    @Test func layoutRoundTrip() throws {
        let display = LayoutDisplay(
            key: DisplayKey(vendor: 1, model: 2, serial: 3), name: "PA278CGV", isBuiltIn: false,
            width: 2560, height: 1440)
        let placement = Placement(
            bundleID: "com.apple.Safari", appName: "Safari", display: 0, workspace: "L1", zone: .left, launch: true)
        let layout = WindowLayout(
            name: "Work", combo: KeyCombo(keyCode: 29, modifiers: KeyCombo.command),
            variants: [LayoutVariant(displays: [display], placements: [placement])], others: .minimize,
            fallback: .none)
        var settings = AppSettings()
        settings.layouts.layouts = [layout]
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.layouts.layouts == [layout])
    }

    @Test func placementDefaults() throws {
        let placement = try JSONDecoder().decode(Placement.self, from: Data(#"{"bundleID":"x"}"#.utf8))
        #expect(placement.zone == .keep)
        #expect(placement.display == 0)
        #expect(!placement.launch)
    }

    @Test func layoutsModuleSwitch() {
        var settings = AppSettings()
        settings.setEnabled(.layouts, false)
        #expect(!settings.layouts.enabled)
        #expect(!settings.isEnabled(.layouts))
        #expect(settings.isEnabled(.switcher))
    }

    // MARK: Shared display sets

    private func display(_ model: UInt32, _ name: String, builtIn: Bool = false) -> LayoutDisplay {
        LayoutDisplay(
            key: DisplayKey(vendor: 1, model: model, serial: 0), name: name, isBuiltIn: builtIn, width: 1512,
            height: 982)
    }

    private func app(_ id: String, display: Int = 0) -> Placement {
        Placement(bundleID: id, appName: id, display: display, zone: .full)
    }

    /// A file from before the shared list: the sets come from the variants, each once.
    @Test func aFileWithoutSetsGetsThemFromItsVariants() throws {
        let builtIn = display(1, "Built-in", builtIn: true)
        let asus = display(2, "PA278CGV")
        var old = AppSettings.defaults
        old.layouts.layouts = [
            WindowLayout(name: "Work", variants: [
                LayoutVariant(displays: [builtIn], placements: [app("a")]),
                LayoutVariant(displays: [asus, builtIn], placements: [app("a")])]),
            WindowLayout(name: "Meeting", variants: [
                LayoutVariant(displays: [builtIn, asus], placements: [app("b")])])
        ]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        var layouts = try #require(json["layouts"] as? [String: Any])
        layouts["displaySets"] = nil
        json["layouts"] = layouts
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.layouts.displaySets.isEmpty)
        #expect(decoded.normalized().layouts.displaySets == [[builtIn], [asus, builtIn]])
    }

    @Test func aSetStaysListedWithoutVariantsAndAnEmptyVariantIsNotKept() {
        let builtIn = display(1, "Built-in", builtIn: true)
        var settings = AppSettings.defaults
        settings.layouts.displaySets = [[builtIn], [builtIn]]
        settings.layouts.layouts = [WindowLayout(name: "Work", variants: [LayoutVariant(displays: [builtIn])])]
        let normalized = settings.normalized().layouts
        #expect(normalized.displaySets == [[builtIn]])
        #expect(normalized.layouts[0].variants.isEmpty)
        #expect(normalized.layoutCount(for: [builtIn]) == 0)
    }

    @Test func removingASetTakesItsVariantsOutOfEveryLayout() {
        let builtIn = display(1, "Built-in", builtIn: true)
        let asus = display(2, "PA278CGV")
        var layouts = LayoutSettings(
            layouts: [
                WindowLayout(name: "A", variants: [
                    LayoutVariant(displays: [builtIn], placements: [app("a")]),
                    LayoutVariant(displays: [asus, builtIn], placements: [app("a")])]),
                WindowLayout(name: "B", variants: [LayoutVariant(displays: [builtIn, asus], placements: [app("b")])])
            ],
            displaySets: [[builtIn], [asus, builtIn]])
        layouts.removeSet([builtIn, asus])
        #expect(layouts.displaySets == [[builtIn]])
        #expect(layouts.layouts.map(\.variants.count) == [1, 0])
    }

    @Test func copyingAVariantFollowsEachDisplayOrFallsBackToTheFirst() {
        let builtIn = display(1, "Built-in", builtIn: true)
        let asus = display(2, "PA278CGV")
        let studio = display(3, "Studio")
        let source = LayoutVariant(displays: [asus, builtIn], placements: [app("a", display: 0), app("b", display: 1)])
        #expect(source.copied(to: [builtIn, asus]).placements.map(\.display) == [1, 0])
        #expect(source.copied(to: [studio, builtIn]).placements.map(\.display) == [0, 1])
        #expect(source.copied(to: [builtIn]).placements.map(\.display) == [0, 0])
    }

    // MARK: Workspaces per set

    /// AeroSpace workspaces: L1…R3 on two monitors, 1…4 on one. Each set keeps its own names.
    @Test func workspaceNamesAreRememberedPerSetAndDisplay() {
        let builtIn = display(1, "Built-in", builtIn: true)
        let left = display(2, "PA278CGV")
        let right = display(3, "PA278CGRV")
        var layouts = LayoutSettings(displaySets: [[builtIn], [left, right]])
        let first = layouts.learnWorkspaces([["L2", "L1"], ["R1"]], for: [left, right])
        let single = layouts.learnWorkspaces([["2", "1", "10"]], for: [builtIn])
        // Seen later, in the other order of the displays, with one new name.
        let more = layouts.learnWorkspaces([["R1", "R3"], ["L1"]], for: [right, left])
        let nothingNew = layouts.learnWorkspaces([["R3"], []], for: [right, left])
        #expect(first && single && more && !nothingNew)
        #expect(layouts.workspaces(on: left, in: [left, right]) == ["L1", "L2"])
        #expect(layouts.workspaces(on: right, in: [right, left]) == ["R1", "R3"])
        #expect(layouts.workspaces(on: builtIn, in: [builtIn]) == ["1", "2", "10"])
        #expect(layouts.workspaces(on: left, in: [left]).isEmpty, "another set")

        layouts.forgetWorkspace("R3", on: right, in: [left, right])
        #expect(layouts.workspaces(on: right, in: [left, right]) == ["R1"])
        layouts.removeSet([builtIn])
        #expect(layouts.knownWorkspaces.count == 1)
    }

    @Test func aWorkspaceAnAppIsPlacedOnIsKnownForItsSet() {
        let builtIn = display(1, "Built-in", builtIn: true)
        var settings = AppSettings.defaults
        var placement = app("a")
        placement.workspace = "3"
        settings.layouts.layouts = [
            WindowLayout(name: "W", variants: [LayoutVariant(displays: [builtIn], placements: [placement])])]
        settings.layouts.knownWorkspaces = [KnownWorkspaces(displays: [display(9, "Gone")], names: [["X"]])]
        let normalized = settings.normalized().layouts
        #expect(normalized.workspaces(on: builtIn, in: [builtIn]) == ["3"])
        #expect(normalized.knownWorkspaces.count == 1, "names of a set that is not on the list go")
    }

    /// Copying from the single display to the pair: "1" does not exist there, the first one of the display does.
    @Test func copyingBetweenSetsTakesTheWorkspaceAtTheSamePosition() {
        let builtIn = display(1, "Built-in", builtIn: true)
        let left = display(2, "PA278CGV")
        let right = display(3, "PA278CGRV")
        var layouts = LayoutSettings(displaySets: [[builtIn], [left, right]])
        layouts.learnWorkspaces([["1", "2", "3", "4"]], for: [builtIn])
        layouts.learnWorkspaces([["L1", "L2", "L3"], ["R1", "R2", "R3"]], for: [left, right])
        func on(_ workspace: String, display: Int = 0) -> Placement {
            Placement(bundleID: workspace, appName: workspace, display: display, workspace: workspace, zone: .full)
        }
        let single = LayoutVariant(displays: [builtIn], placements: [on("1"), on("2"), on("4")])
        #expect(layouts.copied(single, to: [left, right]).placements.map(\.workspace) == ["L1", "L2", "L3"])
        let pair = LayoutVariant(displays: [left, right], placements: [on("L2"), on("R3", display: 1)])
        #expect(layouts.copied(pair, to: [builtIn]).placements.map(\.workspace) == ["2", "3"])
        // The same set: names stay as they are.
        #expect(layouts.copied(pair, to: [left, right]).placements.map(\.workspace) == ["L2", "R3"])
    }

    /// A third monitor: R1 became P1 in AeroSpace; the layouts follow, on that display only.
    @Test func renamingAWorkspaceMovesItsAppsInEveryLayoutOfTheSet() {
        let left = display(2, "PA278CGV")
        let right = display(3, "PA278CGRV")
        func on(_ workspace: String, display: Int) -> Placement {
            Placement(bundleID: workspace + "\(display)", appName: "a", display: display, workspace: workspace, zone: .full)
        }
        var layouts = AppSettings(layouts: LayoutSettings(layouts: [
            WindowLayout(name: "A", variants: [
                LayoutVariant(displays: [left, right], placements: [on("R1", display: 1), on("R1", display: 0)])]),
            WindowLayout(name: "B", variants: [
                LayoutVariant(displays: [right, left], placements: [on("R1", display: 0), on("P1", display: 0)]),
                LayoutVariant(displays: [right], placements: [on("R1", display: 0)])])
        ])).normalized().layouts
        layouts.renameWorkspace("R1", to: "P1", on: right, in: [left, right])
        #expect(layouts.layouts[0].variants[0].placements.map(\.workspace) == ["P1", "R1"], "the left display keeps it")
        #expect(layouts.layouts[1].variants[0].placements.map(\.workspace) == ["P1", "P1"])
        #expect(layouts.layouts[1].variants[1].placements.map(\.workspace) == ["R1"], "another set")
        #expect(layouts.workspaces(on: right, in: [left, right]) == ["P1"])
        #expect(layouts.workspaces(on: left, in: [left, right]) == ["R1"])
    }
}
