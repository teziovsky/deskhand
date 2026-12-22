import CoreGraphics
import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class LayoutsSettingsModelTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("LayoutsSettingsModelTests-\(UUID().uuidString)", isDirectory: true)
    private var applied: [LayoutSettings] = []
    private var arranged: [UUID] = []
    private var captured: [CapturedWindow] = []
    private var running: [OfferedApp] = []
    /// The model under test, so a hook can see its state while it runs.
    private weak var model: LayoutsSettingsModel?
    private var busyDuringHook: [Bool] = []
    private var current = CurrentDisplays([
        .init(key: DisplayKey(vendor: 1, model: 1, serial: 0), name: "Built-in", isBuiltIn: true,
              frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
              visible: CGRect(x: 0, y: 0, width: 1512, height: 945), screenNumber: 1)
    ])

    private lazy var store: SettingsStore = {
        let store = SettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        store.load()
        return store
    }()

    deinit { try? FileManager.default.removeItem(at: root) }

    private func make() -> LayoutsSettingsModel {
        let model = LayoutsSettingsModel(store: store, hooks: .init(
            apply: { [unowned self] in
                applied.append($0)
                return true
            },
            arrange: { [unowned self] in
                arranged.append($0)
                busyDuringHook.append(model?.isArranging ?? false)
            },
            currentDisplays: { [unowned self] in current },
            capture: { [unowned self] _ in
                busyDuringHook.append(model?.isCapturing ?? false)
                return captured
            },
            aerospace: { AeroSpaceLayoutState(workspaceScreens: ["1": 1, "2": 1], visible: ["1"]) },
            setRecording: { _ in },
            runningApps: { [unowned self] in running }))
        self.model = model
        return model
    }

    @Test func addAndDeleteLayout() async {
        let model = make()
        let id = model.addLayout()
        #expect(model.selectedLayout?.name == "Work")
        #expect(store.settings.layouts.layouts.map(\.id) == [id])
        let second = model.addLayout()
        #expect(model.selectedLayoutID == second)
        model.delete(second)
        #expect(model.selectedLayoutID == id)
        #expect(applied.count == 3)
        await model.arrangeNow()
        #expect(arranged == [id])
    }

    @Test func buttonsAreBusyWhileTheirActionRuns() async {
        let model = make()
        model.addLayout()
        #expect(!model.isArranging && !model.isCapturing)
        await model.arrangeNow()
        await model.startCapture()
        #expect(busyDuringHook == [true, true])
        #expect(!model.isArranging && !model.isCapturing)
    }

    @Test func layoutOpensOnItsOwnPage() {
        let model = make()
        let first = model.addLayout()
        #expect(model.path == [first])
        model.goBack()
        #expect(model.path.isEmpty)
        let second = model.addLayout()
        model.goBack()
        model.navigate(to: [first])
        #expect(model.selectedLayoutID == first)
        #expect(model.path == [first])
        model.delete(first)
        #expect(model.path.isEmpty)
        #expect(model.selectedLayoutID == second)
    }

    @Test func saveVariantReplacesSameDisplays() async {
        let model = make()
        model.addLayout()
        captured = [
            CapturedWindow(bundleID: "safari", appName: "Safari", frame: CGRect(x: 0, y: 0, width: 1512, height: 945),
                           display: 0, workspace: "1"),
            CapturedWindow(bundleID: "slack", appName: "Slack", frame: nil, display: 0, workspace: "2")
        ]
        await model.startCapture()
        #expect(model.capture?.include == ["safari", "slack"])
        model.saveCapture()
        #expect(model.selectedLayout?.variants.count == 1)
        #expect(model.variant?.placements.map(\.zone) == [.full, .keep])
        model.setLaunch(bundleID: "safari", true)
        await model.startCapture()
        model.capture?.include = ["safari"]
        model.saveCapture()
        #expect(model.selectedLayout?.variants.count == 1)
        #expect(model.variant?.placements.map(\.bundleID) == ["safari"])
        // "Open if closed" stays.
        #expect(model.variant?.placements.first?.launch == true)
        #expect(model.nowSet == 0)
        #expect(model.settings.displaySets == [current.displays])
    }

    // MARK: Places: ready-made ones and percentages

    private func withSafari() -> LayoutsSettingsModel {
        let model = make()
        model.addLayout()
        model.startEmpty()
        model.addApp(bundleID: "safari", name: "Safari")
        return model
    }

    @Test func aPresetPlacesThePickedApp() {
        let model = withSafari()
        #expect(model.pickedPlacement?.zone == .full)
        model.setPickedZone(ZonePreset.leftTwoThirds.zone)
        #expect(ZonePreset.matching(model.pickedPlacement?.zone ?? .keep) == .leftTwoThirds)
        // Halves and the whole display stay the named zones older files and captures use.
        model.setPickedZone(ZonePreset.rightHalf.zone)
        #expect(model.pickedPlacement?.zone == .right)
        model.setPickedZone(.keep)
        #expect(model.pickedPlacement?.zone == .keep)
        #expect(model.pickedPercent(\.width) == nil)
    }

    @Test func onePercentageChangesAndTheOthersStay() {
        let model = withSafari()
        model.setPickedZone(ZonePreset.rightThird.zone)
        #expect(model.pickedPercent(\.x) == 67)
        model.setPickedPercent(\.height, 60)
        guard case let .frame(x, y, width, height)? = model.pickedPlacement?.zone else {
            Issue.record("expected a frame")
            return
        }
        #expect(abs(x - 2.0 / 3) < 0.0001 && abs(width - 1.0 / 3) < 0.0001, "the third is still exact")
        #expect(y == 0 && height == 0.6)
    }

    @Test func percentagesKeepTheWindowOnTheDisplay() {
        let model = withSafari()
        model.setPickedPercent(\.x, 80)
        #expect(model.pickedPercent(\.x) == 80)
        #expect(model.pickedPercent(\.width) == 20, "the width gives way")
        model.setPickedPercent(\.width, 500)
        #expect(model.pickedPercent(\.width) == 20)
        model.setPickedPercent(\.x, 0)
        model.setPickedPercent(\.width, 100)
        model.setPickedPercent(\.height, 100)
        #expect(model.pickedPlacement?.zone == .full)
    }

    /// A window that keeps its size gets percentages starting from the whole display.
    @Test func aKeptSizeStartsFromTheWholeDisplay() {
        let model = withSafari()
        model.setPickedZone(.keep)
        model.setPickedPercent(\.width, 62)
        #expect(model.pickedPlacement?.zone == .frame(x: 0, y: 0, width: 0.62, height: 1))
    }

    @Test func thePickedAppMovesToAnotherDisplayWithItsPlace() throws {
        let (model, work, _) = try twoLayouts()
        model.open(work)
        model.selectSet(1)
        model.pickedApp = "slack"
        model.setPickedZone(ZonePreset.topHalf.zone)
        model.moveApp("slack", toDisplay: 0)
        let slack = try #require(model.pickedPlacement)
        #expect(slack.display == 0)
        #expect(ZonePreset.matching(slack.zone) == .topHalf)
    }

    /// Two full-screen apps on one workspace were drawn on top of each other, unreadable.
    @Test func appsInTheSamePlaceShareOneWindowOnTheMap() {
        func app(_ id: String, _ zone: Zone) -> Placement {
            Placement(bundleID: id, appName: id, display: 0, zone: zone)
        }
        let windows = WorkspacePreview.windows([
            app("helium", .full), app("slack", .left), app("safari", .frame(x: 0, y: 0, width: 1, height: 1)),
            app("notes", ZonePreset.leftHalf.zone), app("zoom", ZonePreset.rightThird.zone)
        ])
        #expect(windows.map { $0.map(\.bundleID) } == [["helium", "safari"], ["slack", "notes"], ["zoom"]])
    }

    // MARK: Shared display sets

    private let asus = LayoutDisplay(
        key: DisplayKey(vendor: 2, model: 2, serial: 0), name: "PA278CGV", isBuiltIn: false, width: 2560, height: 1440)
    private var builtIn: LayoutDisplay { current.displays[0] }

    /// Two layouts; "Work" is set up for both sets, "Meeting" for the built-in display only.
    private func twoLayouts() throws -> (model: LayoutsSettingsModel, work: UUID, meeting: UUID) {
        let work = WindowLayout(name: "Work", variants: [
            LayoutVariant(displays: [builtIn], placements: [
                Placement(bundleID: "safari", appName: "Safari", display: 0, zone: .full)]),
            LayoutVariant(displays: [asus, builtIn], placements: [
                Placement(bundleID: "safari", appName: "Safari", display: 0, zone: .left, launch: true),
                Placement(bundleID: "slack", appName: "Slack", display: 1, workspace: "R1", zone: .full)])
        ])
        let meeting = WindowLayout(name: "Meeting", variants: [
            LayoutVariant(displays: [builtIn], placements: [
                Placement(bundleID: "zoom", appName: "Zoom", display: 0, zone: .full)])
        ])
        var settings = store.settings
        settings.layouts.layouts = [work, meeting]
        try store.save(settings)
        return (make(), work.id, meeting.id)
    }

    @Test func everyLayoutHasATabForEverySet() throws {
        let (model, _, meeting) = try twoLayouts()
        #expect(model.settings.displaySets == [[builtIn], [asus, builtIn]])
        model.open(meeting)
        #expect(model.tabs.count == 2)
        #expect(model.nowSet == 0)
        #expect(model.selectedSet == 0)
        #expect(model.variant?.placements.map(\.bundleID) == ["zoom"])
        // The set "Meeting" has no places for: a tab, but no variant.
        model.selectSet(1)
        #expect(model.variant == nil)
        #expect(!model.canCapture, "these displays are not connected")
    }

    @Test func startEmptyShowsTheMapAndTheFirstAppSavesTheVariant() throws {
        let (model, _, meeting) = try twoLayouts()
        model.open(meeting)
        model.selectSet(1)
        model.startEmpty()
        #expect(model.variant?.displays == [asus, builtIn])
        #expect(model.selectedLayout?.variants.count == 1, "nothing is saved yet")

        model.addApp(bundleID: "notes", name: "Notes")
        #expect(model.selectedLayout?.variant(for: [asus, builtIn])?.placements.map(\.bundleID) == ["notes"])

        // Without its last app the variant is not kept (the shortcut falls back), but the map stays.
        model.remove(bundleID: "notes")
        #expect(model.selectedLayout?.variant(for: [asus, builtIn]) == nil)
        #expect(model.variant?.placements.isEmpty == true)
    }

    @Test func copyFromTheSameDisplaysKeepsThePlaces() throws {
        let (model, work, meeting) = try twoLayouts()
        model.open(meeting)
        model.selectSet(1)
        let sources = model.copySources
        #expect(sources.map(\.layoutName) == ["Work", "Work", "Meeting"])
        #expect(sources.map(\.sameDisplays) == [true, false, false])
        model.copy(from: sources[0])
        let copied = try #require(model.selectedLayout?.variant(for: [asus, builtIn]))
        #expect(copied.placements == model.settings.layouts.first { $0.id == work }?.variants[1].placements)
        #expect(model.selectedSet == 1)
    }

    @Test func copyFromOtherDisplaysPutsAppsOnTheirDisplayOrTheFirst() throws {
        let (model, _, meeting) = try twoLayouts()
        model.open(meeting)
        model.selectSet(1)
        // "Meeting — Built-in": Zoom was on the built-in display, the second one of this set.
        let own = try #require(model.copySources.first { $0.layoutName == "Meeting" })
        model.copy(from: own)
        #expect(model.variant?.placements.map(\.display) == [1])

        // The other way: an app on a display the target set lacks goes to the first one.
        model.selectSet(0)
        let wide = try #require(model.copySources.first { $0.layoutName == "Work" && $0.appCount == 2 })
        model.copy(from: wide)
        #expect(model.variant?.placements.map(\.display) == [0, 0])
        #expect(model.variant?.placements.first?.launch == true)
    }

    @Test func clearVariantKeepsTheSet() throws {
        let (model, work, _) = try twoLayouts()
        model.open(work)
        model.selectSet(1)
        model.clearVariant()
        #expect(model.variant == nil)
        #expect(model.settings.displaySets.count == 2)
        #expect(model.tabs.count == 2)
    }

    @Test func removingASetRemovesItsVariantEverywhere() throws {
        let (model, work, _) = try twoLayouts()
        model.open(work)
        model.selectSet(1)
        #expect(model.settings.layoutCount(for: [asus, builtIn]) == 1)
        model.removeSet([asus, builtIn])
        #expect(model.settings.displaySets == [[builtIn]])
        #expect(model.settings.layouts.map(\.variants.count) == [1, 1])
        #expect(model.selectedSet == 0)
    }

    @Test func connectedDisplaysCanBeAddedOnceAndShowAsATabBefore() throws {
        let (model, _, _) = try twoLayouts()
        #expect(!model.canAddConnectedDisplays, "already on the list")
        // Another monitor is plugged in: its set is not known yet, but has a tab to capture in.
        let other = LayoutDisplay(
            key: DisplayKey(vendor: 9, model: 9, serial: 0), name: "Studio", isBuiltIn: false, width: 2560,
            height: 1440)
        current = CurrentDisplays([
            .init(key: other.key, name: "Studio", isBuiltIn: false,
                  frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
                  visible: CGRect(x: 0, y: 0, width: 2560, height: 1410), screenNumber: 1)
        ])
        let fresh = make()
        #expect(fresh.tabs.count == 3)
        #expect(fresh.nowSet == 2)
        #expect(fresh.canAddConnectedDisplays)
        fresh.addConnectedDisplays()
        #expect(fresh.settings.displaySets.count == 3)
        #expect(!fresh.canAddConnectedDisplays)
    }

    /// A map still drawn for a variant with more displays may ask for one this variant does not have.
    @Test func workspacesOfADisplayTheVariantLacksAreEmpty() async {
        let model = make()
        model.addLayout()
        captured = [CapturedWindow(
            bundleID: "safari", appName: "Safari", frame: CGRect(x: 0, y: 0, width: 1512, height: 945), display: 0,
            workspace: "1")]
        await model.startCapture()
        model.saveCapture()
        #expect(model.variant != nil)
        #expect(model.workspaces(on: 7).isEmpty)
    }

    @Test func placeAppInZone() async {
        let model = make()
        model.addLayout()
        // An empty variant is not saved any more: "Start Empty" opens the map for the connected displays.
        model.startEmpty()
        await model.appeared()
        #expect(model.workspaces(on: 0) == ["1", "2"])
        model.addApp(bundleID: "safari", name: "Safari")
        #expect(model.pickedApp == "safari")
        model.assign(bundleID: "safari", appName: "Safari", to: .init(display: 0, workspace: "2"))
        model.setPickedZone(.left)
        #expect(model.variant?.placements == [
            Placement(bundleID: "safari", appName: "Safari", display: 0, workspace: "2", zone: .left)
        ])
        model.showWorkspace("Mail", on: 0)
        #expect(model.workspaces(on: 0).contains("Mail"))
        model.remove(bundleID: "safari")
        #expect(model.variant?.placements.isEmpty == true)
        #expect(model.pickedApp == nil)
    }

    @Test func layoutShortcutConflict() {
        let model = make()
        let first = model.addLayout()
        let second = model.addLayout()
        let combo = KeyCombo(keyCode: 29, modifiers: KeyCombo.command | KeyCombo.control)
        model.setCombo(first, combo)
        model.setCombo(second, combo)
        #expect(model.comboError != nil)
        #expect(store.settings.layouts.layouts[1].combo == nil)
        // ⌘⇥ belongs to the switcher.
        model.setCombo(second, KeyCombo(keyCode: 48, modifiers: KeyCombo.command))
        #expect(model.comboError?.contains("Visible desktops") == true)
        model.setCombo(second, nil)
        #expect(model.comboError == nil)
    }

    @Test func keyCapsSplitEveryKey() {
        let combo = KeyCombo(
            keyCode: 29, modifiers: KeyCombo.command | KeyCombo.shift | KeyCombo.option | KeyCombo.control)
        #expect(combo.keyCaps == ["⌃", "⌥", "⇧", "⌘", "0"])
        #expect(KeyCombo(keyCode: 48, modifiers: KeyCombo.command).keyCaps == ["⌘", KeyCombo.keyName(48)])
    }
}

extension LayoutsSettingsModelTests {
    // MARK: Workspaces per set

    /// The single display had 1…4 and also L1, L2, R1…R3, picked up from AeroSpace while it
    /// still had the two monitors' workspaces. What AeroSpace lists shows as tabs, but is not remembered.
    @Test func workspacesAeroSpaceListsAreShownButNotRemembered() async throws {
        let (model, _, meeting) = try twoLayouts()
        model.open(meeting)
        await model.appeared()
        #expect(model.workspaces(on: 0) == ["1", "2"], "live, for the connected display")
        #expect(model.settings.workspaces(on: builtIn, in: [builtIn]).isEmpty)

        // A name typed with "+" is kept, and can be forgotten while no layout places an app on it.
        model.selectSet(1)
        model.startEmpty()
        #expect(model.workspaces(on: 1) == ["R1"], "Slack of the layout Work is placed on it")
        model.showWorkspace("L3", on: 0)
        #expect(model.settings.workspaces(on: asus, in: [asus, builtIn]) == ["L3"])
        #expect(model.canForgetWorkspace("L3", on: 0))
        #expect(!model.canForgetWorkspace("R1", on: 1))
        model.forgetWorkspace("L3", on: 0)
        #expect(model.settings.workspaces(on: asus, in: [asus, builtIn]).isEmpty)
    }

    private func scheme(_ query: String) throws -> WorkspaceScheme {
        try #require(WorkspaceScheme(url: URL(string: "deskhand://workspaces?" + query)!))
    }

    /// L = left, C = middle (or the only display), R = right, for every set of displays.
    @Test func aSchemeNamesTheWorkspacesByPosition() async throws {
        let (model, work, meeting) = try twoLayouts()
        model.apply(try scheme("count=1&1=C1,C2,C3,C4"))
        model.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        #expect(applied.isEmpty, "names do not register the shortcuts again")

        // The single display: only C, although AeroSpace lists "1" and "2" right now.
        model.open(meeting)
        await model.appeared()
        #expect(model.workspaces(on: 0) == ["C1", "C2", "C3", "C4"])

        // The pair (not connected): L on its left display, R on its right one.
        model.open(work)
        model.selectSet(1)
        #expect(model.workspaces(on: 0) == ["L1", "L2", "L3"])
        #expect(model.workspaces(on: 1) == ["R1", "R2", "R3"])
    }

    /// Apps placed under the previous names follow the scheme: same number, the display's own letter.
    @Test func appsFollowANewScheme() throws {
        func on(_ workspace: String?, _ id: String, display: Int = 0) -> Placement {
            Placement(bundleID: id, appName: id, display: display, workspace: workspace, zone: .full)
        }
        var settings = store.settings
        settings.layouts.layouts = [WindowLayout(name: "Old", variants: [
            LayoutVariant(displays: [builtIn], placements: [on("1", "a"), on("4", "b"), on(nil, "c")]),
            LayoutVariant(displays: [asus, builtIn], placements: [
                on("L2", "d"), on("P1", "e", display: 1), on("S3", "f", display: 1), on("X", "g")])
        ])]
        try store.save(settings)
        let model = make()
        model.apply(try scheme("count=1&1=C1,C2,C3,C4"))
        model.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        let variants = try #require(model.settings.layouts.first).variants
        #expect(variants[0].placements.map(\.workspace) == ["C1", "C4", nil])
        #expect(variants[1].placements.map(\.workspace) == ["L2", "R1", "R3", "X"], "a name without a number stays")
        // The old names are not tabs any more.
        #expect(model.settings.workspaces(on: builtIn, in: [builtIn]) == ["C1", "C4"])
    }

    /// The names go with the position: the monitors swapped sides, the left one has L.
    @Test func swappedDisplaysSwapTheirWorkspaces() async throws {
        let (first, _, _) = try twoLayouts()
        first.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        // Now connected, the other way round: the built-in display on the left of the ASUS.
        current = CurrentDisplays([
            .init(key: builtIn.key, name: "Built-in", isBuiltIn: true,
                  frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                  visible: CGRect(x: 0, y: 0, width: 1512, height: 945), screenNumber: 1),
            .init(key: asus.key, name: "PA278CGV", isBuiltIn: false,
                  frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
                  visible: CGRect(x: 1512, y: 0, width: 2560, height: 1410), screenNumber: 2)
        ])
        let model = make()
        model.open(try #require(model.settings.layouts.first?.id))
        await model.appeared()
        let variant = try #require(model.variant)
        let builtInIndex = try #require(variant.displays.firstIndex { $0.isBuiltIn })
        #expect(model.workspaces(on: builtInIndex).first == "L1")
        // Slack was on R1 of the built-in display: it stays on that display, now L1.
        #expect(variant.placements.first { $0.bundleID == "slack" }?.workspace == "L1")
    }

    @Test func anAppCanBeUnpinnedFromItsWorkspaceAndPinnedAgain() throws {
        let (model, work, _) = try twoLayouts()
        model.open(work)
        model.selectSet(1)
        model.pickedApp = "slack"
        #expect(model.pickedPlacement?.workspace == "R1")
        model.setPickedWorkspace(nil)
        #expect(model.pickedPlacement?.workspace == nil)
        // Its place changes without pinning it again.
        model.setPickedZone(ZonePreset.leftHalf.zone)
        #expect(model.pickedPlacement?.workspace == nil)
        #expect(model.pickedPlacement?.zone == .left)
        model.setPickedWorkspace("R2")
        #expect(model.pickedPlacement?.workspace == "R2")
        #expect(model.workspace(shownOn: 1) == "R2")
    }

    @Test func aSchemeNeedsACountAndNames() {
        #expect(WorkspaceScheme(url: URL(string: "deskhand://workspaces?1=a")!) == nil)
        #expect(WorkspaceScheme(url: URL(string: "deskhand://workspaces?count=2")!) == nil)
        #expect(WorkspaceScheme(url: URL(string: "deskhand://switcher-refresh")!) == nil)
        #expect(WorkspaceScheme(url: URL(string: "deskhand://workspaces?count=2&2=R1,%20R2&9=x")!)
            == WorkspaceScheme(displayCount: 2, names: [[], ["R1", "R2"]]))
    }

    @Test func renamingAWorkspaceKeepsItsAppsAndShowsTheNewTab() throws {
        let (model, work, _) = try twoLayouts()
        model.open(work)
        model.selectSet(1)
        #expect(model.workspaces(on: 1) == ["R1"])
        model.renameWorkspace("R1", to: " P1 ", on: 1)
        #expect(model.workspaces(on: 1) == ["P1"])
        #expect(model.workspace(shownOn: 1) == "P1")
        #expect(model.variant?.placements.first { $0.bundleID == "slack" }?.workspace == "P1")
    }
}

extension LayoutsSettingsModelTests {
    // MARK: The matrix (mockup C of layouts-redesign): a row per app, a column per workspace

    @Test func theMatrixHasAColumnPerWorkspaceAndAnAnyColumnPerDisplayFromTheLeft() throws {
        let (model, work, _) = try twoLayouts()
        model.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        model.open(work)
        model.selectSet(1)
        #expect(model.matrixDisplays.map(\.display) == [0, 1])
        #expect(model.matrixDisplays.map(\.title) == ["PA278CGV", CurrentDisplays.title([builtIn])])
        #expect(model.matrixColumns.map(\.workspace) == ["L1", "L2", "L3", nil, "R1", "R2", "R3", nil])
        #expect(model.matrixColumns.map(\.display) == [0, 0, 0, 0, 1, 1, 1, 1])
    }

    /// The columns go from the left as the displays stand now, whatever order the variant saved them in.
    @Test func theMatrixFollowsWhereTheDisplaysStand() async throws {
        let (first, _, _) = try twoLayouts()
        first.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        current = CurrentDisplays([
            .init(key: builtIn.key, name: "Built-in", isBuiltIn: true,
                  frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                  visible: CGRect(x: 0, y: 0, width: 1512, height: 945), screenNumber: 1),
            .init(key: asus.key, name: "PA278CGV", isBuiltIn: false,
                  frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
                  visible: CGRect(x: 1512, y: 0, width: 2560, height: 1410), screenNumber: 2)
        ])
        let model = make()
        model.open(try #require(model.settings.layouts.first?.id))
        await model.appeared()
        let variant = try #require(model.variant)
        let builtInIndex = try #require(variant.displays.firstIndex { $0.isBuiltIn })
        #expect(model.matrixDisplays.first?.display == builtInIndex)
        #expect(model.matrixColumns.first?.workspace == "L1")
    }

    @Test func aCellPutsTheAppOnThatWorkspaceAndKeepsItsPlace() throws {
        let (model, work, _) = try twoLayouts()
        model.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        model.open(work)
        model.selectSet(1)
        model.assign(bundleID: "safari", appName: "Safari", to: .init(display: 1, workspace: "R3"))
        let safari = try #require(model.variant?.placements.first { $0.bundleID == "safari" })
        #expect(safari.display == 1)
        #expect(safari.workspace == "R3")
        #expect(safari.zone == .left, "its place stays")
        #expect(safari.launch, "and so does Open if closed")

        // A running app that is not in the layout joins it, full screen.
        model.assign(bundleID: "notes", appName: "Notes", to: .init(display: 0, workspace: nil))
        let notes = try #require(model.variant?.placements.first { $0.bundleID == "notes" })
        #expect(notes.display == 0)
        #expect(notes.workspace == nil)
        #expect(notes.zone == .full)
        #expect(!notes.launch)
    }

    @Test func arrowsMoveTheAppToTheNextColumn() throws {
        let (model, work, _) = try twoLayouts()
        model.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        model.open(work)
        model.selectSet(1)
        func slack() -> MatrixColumn? {
            model.variant?.placements.first { $0.bundleID == "slack" }
                .map { .init(display: $0.display, workspace: $0.workspace) }
        }
        #expect(slack() == .init(display: 1, workspace: "R1"))
        model.move(bundleID: "slack", by: -1)
        #expect(slack() == .init(display: 0, workspace: nil), "the left display's Any column")
        model.move(bundleID: "slack", by: 1)
        #expect(slack() == .init(display: 1, workspace: "R1"))
        model.move(bundleID: "slack", by: 10)
        #expect(slack() == .init(display: 1, workspace: nil), "no further than the last column")
        #expect(model.variant?.placements.first { $0.bundleID == "slack" }?.zone == .full)
    }

    /// The place popover's display picker: a pinned app keeps its workspace's number (L2 → R2).
    @Test func anotherDisplayKeepsTheWorkspaceNumber() throws {
        let (model, work, _) = try twoLayouts()
        model.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        model.open(work)
        model.selectSet(1)
        model.assign(bundleID: "slack", appName: "Slack", to: .init(display: 1, workspace: "R2"))
        model.moveApp("slack", toDisplay: 0)
        let slack = try #require(model.variant?.placements.first { $0.bundleID == "slack" })
        #expect(slack.display == 0)
        #expect(slack.workspace == "L2")
        #expect(slack.zone == .full)
        model.moveApp("safari", toDisplay: 1)
        let safari = try #require(model.variant?.placements.first { $0.bundleID == "safari" })
        #expect(safari.display == 1)
        #expect(safari.workspace == nil, "not pinned stays not pinned")
        #expect(safari.zone == .left)
    }

    /// Copy From the single display into the pair: the copied C-names follow the scheme and leave no columns.
    @Test func copyingFromOneDisplayLeavesNoStrayColumns() async throws {
        let (model, _, meeting) = try twoLayouts()
        model.apply(try scheme("count=1&1=C1,C2,C3,C4"))
        model.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        model.open(meeting)
        model.selectSet(0)
        model.assign(bundleID: "zoom", appName: "Zoom", to: .init(display: 0, workspace: "C2"))
        model.selectSet(1)
        let source = try #require(model.copySources.first { $0.layoutName == "Meeting" })
        model.copy(from: source)
        await model.appeared()
        #expect(model.matrixColumns.compactMap(\.workspace) == ["L1", "L2", "L3", "R1", "R2", "R3"])
        #expect(model.variant?.placements.first { $0.bundleID == "zoom" }?.workspace == "R2", "the same number")
    }

    /// A set's place popover listed C1…C4 and also L2 and R1, names remembered from before the
    /// scheme. Opening the page forgets the ones the scheme replaces, for sets that are not connected too.
    @Test func namesTheSchemeReplacesAreForgottenForEverySet() async throws {
        let (first, _, _) = try twoLayouts()
        first.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        var settings = store.settings
        settings.layouts.learnWorkspaces([["C2", "L4"], ["1"]], for: [asus, builtIn])
        try store.save(settings)
        let model = make()
        await model.appeared()
        #expect(model.settings.workspaces(on: asus, in: [asus, builtIn]) == ["L4"], "L4 has no counterpart and stays")
        #expect(model.settings.workspaces(on: builtIn, in: [asus, builtIn]) == ["R1"], "Slack's, and no \"1\"")
    }

    @Test func rowsGoByWorkspaceOrByName() throws {
        let (model, work, _) = try twoLayouts()
        model.apply(try scheme("count=2&1=L1,L2,L3&2=R1,R2,R3"))
        model.open(work)
        model.selectSet(1)
        model.assign(bundleID: "zoom", appName: "Zoom", to: .init(display: 0, workspace: "L1"))
        #expect(model.rows(byName: false).map(\.bundleID) == ["zoom", "safari", "slack"])
        #expect(model.rows(byName: true).map(\.bundleID) == ["safari", "slack", "zoom"])
    }

    @Test func runningAppsNotInTheLayoutAreOfferedByName() throws {
        running = [
            OfferedApp(bundleID: "safari", name: "Safari"), OfferedApp(bundleID: "notes", name: "Notes"),
            OfferedApp(bundleID: "figma", name: "Figma"), OfferedApp(bundleID: "notes", name: "Notes")
        ]
        let (model, work, _) = try twoLayouts()
        model.open(work)
        model.selectSet(1)
        model.refreshRunningApps()
        #expect(model.otherRunningApps.map(\.bundleID) == ["figma", "notes"])
        model.assign(bundleID: "notes", appName: "Notes", to: .init(display: 0, workspace: nil))
        #expect(model.otherRunningApps.map(\.bundleID) == ["figma"])
    }
}
