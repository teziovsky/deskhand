import Foundation
import Observation
import DeskhandCore

/// An app that runs now, offered for a layout.
struct OfferedApp: Hashable, Identifiable, Sendable {
    let bundleID: String
    let name: String
    var id: String { bundleID }
}

/// A column of the layout's matrix: a workspace of a display, or (nil) the display's "Any" column for an app
/// that is not pinned to a workspace.
struct MatrixColumn: Hashable, Sendable {
    let display: Int
    let workspace: String?
}

/// The Layouts page: the shared sets of displays, the layouts with one variant per set, the matrix of apps
/// and workspaces with the place popover, and the capture sheet.
@Observable
final class LayoutsSettingsModel {
    struct Hooks {
        /// Applies the settings to the running module; false when a shortcut could not be registered.
        var apply: (LayoutSettings) -> Bool
        /// Returns when the run ends (opened apps included).
        var arrange: (UUID) async -> Void
        var currentDisplays: () -> CurrentDisplays
        var capture: (CurrentDisplays) async -> [CapturedWindow]
        var aerospace: () async -> AeroSpaceLayoutState?
        /// A shortcut recorder started (true) or stopped: the switcher lets go of ⌘⇥ meanwhile.
        var setRecording: (Bool) -> Void
        /// The apps running now, that "Running, not in this layout" offers.
        var runningApps: () -> [OfferedApp] = { [] }
    }

    /// The capture sheet (mockup C).
    struct Capture: Identifiable {
        let id = UUID()
        let current: CurrentDisplays
        let windows: [CapturedWindow]
        var include: Set<String>
        var snap = true
    }

    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let hooks: Hooks
    private(set) var settings: LayoutSettings
    private(set) var saveError: String?
    private(set) var registrationError: String?
    private(set) var comboError: String?
    private(set) var selectedLayoutID: UUID?
    /// The set of displays the layout's page shows (an index into `tabs`).
    private(set) var selectedSet: Int?
    /// "Start Empty" (or an edit) on a set the layout is not set up for: the matrix shows without a saved variant.
    private(set) var startedEmpty = false
    private(set) var current: CurrentDisplays
    private(set) var aerospace: AeroSpaceLayoutState?
    var capture: Capture?
    /// "Capture Current Windows…" is reading the windows: the button shows a spinner.
    private(set) var isCapturing = false
    /// "Arrange Now" is running: the button shows a spinner.
    private(set) var isArranging = false
    /// The app whose place popover is open (bundle id): the palette and the percentage fields place it.
    var pickedApp: String? {
        didSet {
            // Its workspace counts as shown, so an app added from the open panel lands next to it.
            if let placement = pickedPlacement, let workspace = placement.workspace {
                shownWorkspace[placement.display] = workspace
            }
        }
    }
    /// The workspace tab shown per display of the selected variant.
    private(set) var shownWorkspace: [Int: String] = [:]
    @ObservationIgnored private var isReadingWorkspaces = false
    /// Pushed layout pages (one at most).
    private(set) var path: [UUID] = []
    /// The apps running when the page last looked (`refreshRunningApps`).
    private(set) var runningApps: [OfferedApp] = []

    init(store: SettingsStore, hooks: Hooks) {
        self.store = store
        self.hooks = hooks
        settings = store.settings.layouts
        current = hooks.currentDisplays()
        selectedLayoutID = settings.layouts.first?.id
        selectNowSet()
    }

    /// Another layout's variant that "Copy From" offers.
    struct CopySource: Identifiable, Equatable {
        let layoutID: UUID
        let displays: [LayoutDisplay]
        let layoutName: String
        let setTitle: String
        let appCount: Int
        /// For the same displays as the selected set: the places carry over as they are.
        let sameDisplays: Bool

        var id: String { layoutID.uuidString + "|" + setTitle }
    }

    func refresh() {
        settings = store.settings.layouts
        if !settings.layouts.contains(where: { $0.id == selectedLayoutID }) {
            selectedLayoutID = settings.layouts.first?.id
        }
        path = path.filter { id in settings.layouts.contains { $0.id == id } }
        clampSet()
    }

    func navigate(to newPath: [UUID]) {
        if let id = newPath.last, id != selectedLayoutID { selectLayout(id) }
        path = newPath
    }

    func goBack() {
        if !path.isEmpty { path.removeLast() }
    }

    /// Opens the layout's page.
    func open(_ id: UUID) { navigate(to: [id]) }

    /// The page shows: read the displays and AeroSpace's workspaces again.
    func appeared() async {
        current = hooks.currentDisplays()
        refreshRunningApps()
        if selectedSet == nil { selectNowSet() }
        await workspacesChanged()
    }

    var selectedLayout: WindowLayout? { settings.layouts.first { $0.id == selectedLayoutID } }

    // MARK: Display sets

    /// The sets a layout's page offers: the shared list, and the displays connected now while they are not
    /// on it yet (capturing or placing an app there adds them).
    var tabs: [[LayoutDisplay]] {
        let connected = current.displays
        guard !connected.isEmpty, !settings.displaySets.contains(where: { $0.isSameSet(as: connected) }) else {
            return settings.displaySets
        }
        return settings.displaySets + [connected]
    }

    /// The tab of the displays connected now.
    var nowSet: Int? { tabs.firstIndex { $0.isSameSet(as: current.displays) } }

    var selectedDisplays: [LayoutDisplay]? {
        guard let index = selectedSet, tabs.indices.contains(index) else { return nil }
        return tabs[index]
    }

    func isNow(_ displays: [LayoutDisplay]) -> Bool { displays.isSameSet(as: current.displays) }

    /// The connected displays are a set the list does not have yet.
    var canAddConnectedDisplays: Bool {
        !current.displays.isEmpty && !settings.displaySets.contains { $0.isSameSet(as: current.displays) }
    }

    func addConnectedDisplays() {
        guard canAddConnectedDisplays else { return }
        let connected = current.displays
        change { $0.displaySets.append(connected) }
    }

    /// Takes the set off the list and its variant out of every layout.
    func removeSet(_ displays: [LayoutDisplay]) {
        change { $0.removeSet(displays) }
        startedEmpty = false
        clampSet()
    }

    /// The selected layout's variant for the selected set; an empty one after "Start Empty"; nil while the
    /// layout is not set up for these displays.
    var variant: LayoutVariant? {
        guard let layout = selectedLayout, let displays = selectedDisplays else { return nil }
        return layout.variant(for: displays) ?? (startedEmpty ? LayoutVariant(displays: displays) : nil)
    }

    /// "Capture Current Windows…" reads the connected displays, so it belongs to their tab.
    var canCapture: Bool { selectedSet != nil && selectedSet == nowSet }

    func selectLayout(_ id: UUID) {
        selectedLayoutID = id
        comboError = nil
        pickedApp = nil
        shownWorkspace = [:]
        selectNowSet()
    }

    func selectSet(_ index: Int) {
        selectedSet = index
        startedEmpty = false
        pickedApp = nil
        shownWorkspace = [:]
    }

    /// The matrix opens for a set the layout has no places for yet; the first app placed saves the variant.
    func startEmpty() {
        guard selectedDisplays != nil else { return }
        startedEmpty = true
    }

    private func selectNowSet() {
        startedEmpty = false
        selectedSet = nowSet ?? (tabs.isEmpty ? nil : 0)
    }

    private func clampSet() {
        if let index = selectedSet, tabs.indices.contains(index) { return }
        selectNowSet()
    }

    // MARK: Layouts

    @discardableResult
    func addLayout() -> UUID {
        let number = settings.layouts.count + 1
        let name = number == 1
            ? String(localized: "Work", bundle: .module) : String(localized: "Layout \(number)", bundle: .module)
        let layout = WindowLayout(name: name)
        change { $0.layouts.append(layout) }
        open(layout.id)
        return layout.id
    }

    func delete(_ id: UUID) {
        change { $0.layouts.removeAll { $0.id == id } }
        path.removeAll { $0 == id }
        if selectedLayoutID == id { selectedLayoutID = settings.layouts.first?.id }
        selectNowSet()
    }

    func rename(_ id: UUID, to name: String) {
        editLayout(id) { $0.name = name }
    }

    /// Refuses a combination another shortcut of the app uses.
    func setCombo(_ id: UUID, _ combo: KeyCombo?) {
        if let combo, let conflict = conflict(for: combo, excluding: id) {
            comboError = conflict
            return
        }
        comboError = nil
        editLayout(id) { $0.combo = combo }
    }

    func conflict(for combo: KeyCombo, excluding id: UUID) -> String? {
        if let other = settings.layouts.first(where: { $0.id != id && $0.combo == combo }) {
            return String(localized: "Already used by “\(other.name)”.", bundle: .module)
        }
        if store.settings.shelf.showHideShortcut == combo {
            return String(localized: "Already used to show the shelf.", bundle: .module)
        }
        if let shortcut = store.settings.switcher.shortcuts.first(where: {
            $0.combo == combo || (!$0.exceptionApps.isEmpty && $0.exceptionCombo == combo)
        }) {
            return String(localized: "Already used by the window switcher (“\(shortcut.name)”).", bundle: .module)
        }
        return nil
    }

    func setOthers(_ policy: WindowLayout.OthersPolicy) {
        guard let id = selectedLayoutID else { return }
        editLayout(id) { $0.others = policy }
    }

    func setFallback(_ fallback: WindowLayout.Fallback) {
        guard let id = selectedLayoutID else { return }
        editLayout(id) { $0.fallback = fallback }
    }

    func arrangeNow() async {
        guard !isArranging, let id = selectedLayoutID else { return }
        isArranging = true
        defer { isArranging = false }
        await hooks.arrange(id)
    }

    func setRecording(_ recording: Bool) { hooks.setRecording(recording) }

    // MARK: Variants

    /// Replaces the selected layout's variant for the same displays, or adds one, and shows its tab.
    func saveVariant(_ variant: LayoutVariant) {
        guard let id = selectedLayoutID else { return }
        editLayout(id) { layout in
            if let same = layout.variants.firstIndex(where: { $0.hasSameDisplays(as: variant.displays) }) {
                layout.variants[same] = variant
            } else {
                layout.variants.append(variant)
            }
        }
        if let index = tabs.firstIndex(where: { $0.isSameSet(as: variant.displays) }) {
            selectSet(index)
        }
    }

    /// The selected layout is no longer set up for the selected set (the set itself stays).
    func clearVariant() {
        guard let id = selectedLayoutID, let displays = selectedDisplays else { return }
        editLayout(id) { $0.variants.removeAll { $0.hasSameDisplays(as: displays) } }
        startedEmpty = false
        pickedApp = nil
    }

    /// Every other variant, of this layout and the others: the ones for the same displays first.
    var copySources: [CopySource] {
        guard let target = selectedDisplays else { return [] }
        let sources = settings.layouts.flatMap { layout in
            layout.variants.compactMap { variant -> CopySource? in
                let same = variant.hasSameDisplays(as: target)
                if layout.id == selectedLayoutID, same { return nil }
                let name = layout.name.isEmpty ? String(localized: "Untitled", bundle: .module) : layout.name
                return CopySource(
                    layoutID: layout.id, displays: variant.displays, layoutName: name,
                    setTitle: CurrentDisplays.title(variant.displays), appCount: variant.placements.count,
                    sameDisplays: same)
            }
        }
        return sources.filter(\.sameDisplays) + sources.filter { !$0.sameDisplays }
    }

    /// The selected set gets that variant's apps (replacing what it had).
    func copy(from source: CopySource) {
        guard let target = selectedDisplays,
              let variant = settings.layouts.first(where: { $0.id == source.layoutID })?
                  .variant(for: source.displays) else { return }
        saveVariant(settings.copied(variant, to: target))
        // "C1" of the single display becomes "L1" on the left one of a pair.
        change(reapply: false) { $0.conformWorkspaces(of: self.order(of: target)) }
    }

    func startCapture() async {
        guard !isCapturing else { return }
        isCapturing = true
        defer { isCapturing = false }
        let current = hooks.currentDisplays()
        self.current = current
        let windows = LayoutCapturer.firstPerApp(await hooks.capture(current))
        // Apps already in the variant for these displays stay switched on; the first time, all of them.
        let existing = selectedLayout?.variant(for: current.displays)
        let include = existing.map { variant in Set(variant.placements.map(\.bundleID)) }
            .flatMap { $0.isEmpty ? nil : $0 } ?? Set(windows.map(\.bundleID))
        capture = Capture(current: current, windows: windows, include: include)
    }

    func saveCapture() {
        guard let capture else { return }
        var variant = LayoutCapturer.variant(
            from: capture.windows, current: capture.current, snap: capture.snap, include: capture.include)
        // "Open if closed" survives a new capture.
        if let old = selectedLayout?.variants.first(where: { $0.hasSameDisplays(as: variant.displays) }) {
            for index in variant.placements.indices {
                variant.placements[index].launch = old.placements
                    .first { $0.bundleID == variant.placements[index].bundleID }?.launch ?? false
            }
        }
        saveVariant(variant)
        self.capture = nil
    }

    // MARK: Places

    /// Puts an app in a zone of the selected variant (replacing where it was).
    func place(bundleID: String, appName: String, display: Int, workspace: String?, zone: Zone) {
        editVariant { variant in
            let launch = variant.placements.first { $0.bundleID == bundleID }?.launch ?? false
            let placement = Placement(
                bundleID: bundleID, appName: appName, display: display, workspace: workspace, zone: zone,
                launch: launch)
            if let index = variant.placements.firstIndex(where: { $0.bundleID == bundleID }) {
                variant.placements[index] = placement
            } else {
                variant.placements.append(placement)
            }
        }
    }

    var pickedPlacement: Placement? {
        guard let pickedApp else { return nil }
        return variant?.placements.first { $0.bundleID == pickedApp }
    }

    /// The picked app gets this place on the display it is on; its workspace (or having none) stays.
    func setPickedZone(_ zone: Zone) {
        guard let placement = pickedPlacement else { return }
        place(
            bundleID: placement.bundleID, appName: placement.appName, display: placement.display,
            workspace: placement.workspace, zone: zone.canonical)
    }

    /// Pins the picked app to a workspace of its display, or (nil) unpins it: the layout then only gives it
    /// its display and place, on whatever workspace its window is.
    func setPickedWorkspace(_ name: String?) {
        guard let placement = pickedPlacement, placement.workspace != name else { return }
        place(
            bundleID: placement.bundleID, appName: placement.appName, display: placement.display,
            workspace: name, zone: placement.zone)
        if let name { shownWorkspace[placement.display] = name }
    }

    /// One of the picked app's four percentages (0…100) changes; the others stay exactly as they are, so a
    /// third stays a third. A window that keeps its size starts from the whole display.
    func setPickedPercent(_ component: WritableKeyPath<Zone.UnitRect, Double>, _ percent: Int) {
        guard let placement = pickedPlacement else { return }
        var rect = placement.zone.unitRect ?? Zone.full.unitRect ?? .init(x: 0, y: 0, width: 1, height: 1)
        rect[keyPath: component] = Double(min(max(percent, 0), 100)) / 100
        setPickedZone(rect.clamped().zone)
    }

    func pickedPercent(_ component: KeyPath<Zone.UnitRect, Double>) -> Int? {
        pickedPlacement?.zone.unitRect.map { Int(($0[keyPath: component] * 100).rounded()) }
    }

    func remove(bundleID: String) {
        editVariant { $0.placements.removeAll { $0.bundleID == bundleID } }
        if pickedApp == bundleID { pickedApp = nil }
    }

    func setLaunch(bundleID: String, _ on: Bool) {
        editVariant { variant in
            if let index = variant.placements.firstIndex(where: { $0.bundleID == bundleID }) {
                variant.placements[index].launch = on
            }
        }
    }

    /// An app picked in the open panel joins the variant in the matrix's first column (the left display's
    /// first workspace), full screen.
    func addApp(bundleID: String, name: String) {
        guard variant?.placements.contains(where: { $0.bundleID == bundleID }) == false else {
            pickedApp = bundleID
            return
        }
        let first = matrixColumns.first ?? MatrixColumn(display: 0, workspace: nil)
        place(bundleID: bundleID, appName: name, display: first.display, workspace: first.workspace, zone: .full)
        pickedApp = bundleID
    }

    // MARK: Saving

    /// Edits the selected set's variant: one that was not saved yet is saved with its first app, and one
    /// that lost its last app is not kept (the matrix stays open for the next one).
    private func editVariant(_ edit: (inout LayoutVariant) -> Void) {
        guard let id = selectedLayoutID, var edited = variant else { return }
        edit(&edited)
        startedEmpty = true
        editLayout(id) { layout in
            layout.variants.removeAll { $0.hasSameDisplays(as: edited.displays) }
            if !edited.placements.isEmpty { layout.variants.append(edited) }
        }
    }

    private func editLayout(_ id: UUID, _ edit: (inout WindowLayout) -> Void) {
        change { settings in
            if let index = settings.layouts.firstIndex(where: { $0.id == id }) { edit(&settings.layouts[index]) }
        }
    }

    /// - Parameter reapply: false for changes the running module does not care about (workspace names):
    ///   the shortcuts are not registered again.
    private func change(reapply: Bool = true, _ edit: (inout LayoutSettings) -> Void) {
        var app = store.settings
        edit(&app.layouts)
        guard app.layouts != store.settings.layouts else { return }
        do {
            try store.save(app)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
            return
        }
        settings = store.settings.layouts
        guard reapply else { return }
        registrationError = hooks.apply(settings)
            ? nil
            : String(
                localized: "Some shortcuts could not be registered: macOS or another app uses them.", bundle: .module)
    }
}

// MARK: Workspaces

extension LayoutsSettingsModel {
    /// A set's displays from the left: as they stand now when the set is connected, else as they were saved.
    /// Workspace names go by this position (whichever display is on the left has the L workspaces).
    func order(of set: [LayoutDisplay]) -> [LayoutDisplay] {
        if set.isSameSet(as: current.displays) { return current.displays }
        return settings.displaySets.first { $0.isSameSet(as: set) } ?? set
    }

    /// Workspace columns for a display of the selected variant. With a scheme for sets of this size: its names
    /// for the display's position, and nothing AeroSpace happens to list. Without one: AeroSpace's own while
    /// these displays are connected. Always also names typed with "+" and the ones the variant's apps use.
    func workspaces(on display: Int) -> [String] {
        // A view drawn for a variant with more displays may still ask while SwiftUI takes it down.
        guard let variant, variant.displays.indices.contains(display) else { return [] }
        let target = variant.displays[display]
        let order = order(of: variant.displays)
        let scheme = order.firstIndex { $0.isSame(as: target) }
            .map { settings.schemeWorkspaces(at: $0, of: order.count) } ?? []
        var names = scheme + settings.workspaces(on: target, in: variant.displays)
        if scheme.isEmpty, variant.hasSameDisplays(as: current.displays), let aerospace,
           let currentIndex = current.displays.firstIndex(where: { $0.isSame(as: target) }) {
            let screen = current.screenNumbers[currentIndex]
            names += aerospace.workspaceScreens.filter { $0.value == screen }.map(\.key)
        }
        for placement in variant.placements where placement.display == display {
            if let workspace = placement.workspace { names.append(workspace) }
        }
        names.append(contentsOf: shownWorkspace[display].map { [$0] } ?? [])
        return Array(Set(names)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func workspace(shownOn display: Int) -> String? {
        shownWorkspace[display] ?? workspaces(on: display).first
    }

    /// Shows a workspace's tab; a name typed with "+" is remembered for this set of displays.
    func showWorkspace(_ name: String, on display: Int) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        shownWorkspace[display] = trimmed
        guard let variant, variant.displays.indices.contains(display) else { return }
        var names = Array(repeating: [String](), count: variant.displays.count)
        names[display] = [trimmed]
        change(reapply: false) { $0.learnWorkspaces(names, for: variant.displays) }
    }

    /// A workspace can be taken off the display's tabs while no app of any layout is placed on it there
    /// (one that is would bring the name straight back).
    func canForgetWorkspace(_ name: String, on display: Int) -> Bool {
        guard let variant, variant.displays.indices.contains(display) else { return false }
        if variant.placements.contains(where: { $0.display == display && $0.workspace == name }) { return false }
        let target = variant.displays[display]
        return !settings.layouts.contains { layout in
            guard let other = layout.variant(for: variant.displays) else { return false }
            return other.placements.contains { placement in
                placement.workspace == name && other.displays.indices.contains(placement.display)
                    && other.displays[placement.display].isSame(as: target)
            }
        }
    }

    func forgetWorkspace(_ name: String, on display: Int) {
        guard canForgetWorkspace(name, on: display), let variant, variant.displays.indices.contains(display)
        else { return }
        if shownWorkspace[display] == name { shownWorkspace[display] = nil }
        change(reapply: false) { $0.forgetWorkspace(name, on: variant.displays[display], in: variant.displays) }
    }

    /// The workspace has another name in AeroSpace now: its tab, and the apps every layout places on it on
    /// this display of this set, take the new name.
    func renameWorkspace(_ name: String, to newName: String, on display: Int) {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != name, let variant, variant.displays.indices.contains(display)
        else { return }
        change { $0.renameWorkspace(name, to: trimmed, on: variant.displays[display], in: variant.displays) }
        if shownWorkspace[display] == name || shownWorkspace[display] == nil { shownWorkspace[display] = trimmed }
    }

    /// AeroSpace's workspaces changed (or the page shows): read them again for the tabs of the connected
    /// displays. Nothing is remembered from this: right after the displays change AeroSpace still has the
    /// previous set's workspaces, and remembering those put L1…R3 on the single display.
    func workspacesChanged() async {
        guard !isReadingWorkspaces else { return }
        isReadingWorkspaces = true
        defer { isReadingWorkspaces = false }
        current = hooks.currentDisplays()
        aerospace = await hooks.aerospace()
        conformConnectedSet()
        conformSchemedSets()
    }

    /// Every set with a scheme for its size follows it, connected or not (names remembered from before the
    /// scheme would show as workspaces of their own).
    func conformSchemedSets() {
        let sets = settings.displaySets.filter { set in
            settings.workspaceSchemes.contains { $0.displayCount == set.count }
        }
        guard !sets.isEmpty else { return }
        change(reapply: false) { settings in
            for set in sets { settings.conformWorkspaces(of: self.order(of: set)) }
        }
    }

    /// The window manager setup said what the workspaces of sets with this many displays are called, from
    /// the left. The scheme is kept, and the apps of every such set follow it (`conformWorkspaces`).
    func apply(_ scheme: WorkspaceScheme) {
        current = hooks.currentDisplays()
        change(reapply: false) { settings in
            settings.setScheme(scheme)
            for set in settings.displaySets where set.count == scheme.displayCount {
                settings.conformWorkspaces(of: self.order(of: set))
            }
        }
    }

    /// The connected displays may stand in another order than last time: their apps follow the scheme.
    func conformConnectedSet() {
        let connected = current.displays
        guard !connected.isEmpty else { return }
        change(reapply: false) { $0.conformWorkspaces(of: connected) }
    }
}

// MARK: Matrix

extension LayoutsSettingsModel {
    /// A display of the selected variant with its workspace columns.
    struct MatrixDisplay: Identifiable, Equatable {
        let display: Int
        let title: String
        let workspaces: [String]
        var id: Int { display }
        /// Its workspaces, then its "Any" column.
        var columns: [MatrixColumn] {
            (workspaces.map(Optional.some) + [nil]).map { MatrixColumn(display: display, workspace: $0) }
        }
    }

    /// The selected variant's displays from the left (as they stand now when connected).
    var matrixDisplays: [MatrixDisplay] {
        guard let variant else { return [] }
        var indices = order(of: variant.displays).compactMap { display in
            variant.displays.firstIndex { $0.isSame(as: display) }
        }
        indices += variant.displays.indices.filter { !indices.contains($0) }
        return indices.map { index in
            MatrixDisplay(
                display: index, title: CurrentDisplays.title([variant.displays[index]]),
                workspaces: workspaces(on: index))
        }
    }

    var matrixColumns: [MatrixColumn] { matrixDisplays.flatMap(\.columns) }

    /// The app goes to that display and workspace (or none), keeping its place and "Open if closed"; an app
    /// not in the variant yet joins it full screen.
    func assign(bundleID: String, appName: String, to column: MatrixColumn) {
        let existing = variant?.placements.first { $0.bundleID == bundleID }
        place(bundleID: bundleID, appName: existing?.appName ?? appName, display: column.display,
              workspace: column.workspace, zone: existing?.zone ?? .full)
    }

    /// The app moves to another display, keeping its place; pinned, it takes the workspace at the same
    /// position there (L2 → R2), and not pinned it stays so.
    func moveApp(_ bundleID: String, toDisplay display: Int) {
        guard let placement = variant?.placements.first(where: { $0.bundleID == bundleID }),
              placement.display != display else { return }
        var workspace: String?
        if let pinned = placement.workspace {
            let names = workspaces(on: display)
            let position = workspaces(on: placement.display).firstIndex(of: pinned) ?? 0
            workspace = names.isEmpty ? nil : names[min(position, names.count - 1)]
        }
        assign(bundleID: bundleID, appName: placement.appName, to: MatrixColumn(display: display, workspace: workspace))
    }

    /// ← / →: the app moves to the previous or next column, no further than the first or the last one.
    func move(bundleID: String, by step: Int) {
        let columns = matrixColumns
        guard !columns.isEmpty, let placement = variant?.placements.first(where: { $0.bundleID == bundleID })
        else { return }
        let index = columns.firstIndex(of: MatrixColumn(display: placement.display, workspace: placement.workspace))
        let target = min(max((index ?? (step > 0 ? -1 : columns.count)) + step, 0), columns.count - 1)
        guard target != index else { return }
        assign(bundleID: bundleID, appName: placement.appName, to: columns[target])
    }

    /// The variant's apps: by the column they are in (from the left), or by name.
    func rows(byName: Bool) -> [Placement] {
        guard let placements = variant?.placements else { return [] }
        let columns = matrixColumns
        func column(_ placement: Placement) -> Int {
            columns.firstIndex(of: MatrixColumn(display: placement.display, workspace: placement.workspace))
                ?? columns.count
        }
        return placements.sorted { first, second in
            let names = first.appName.localizedStandardCompare(second.appName) == .orderedAscending
            if byName { return names }
            let (left, right) = (column(first), column(second))
            return left != right ? left < right : names
        }
    }

    /// Apps running now that the variant does not place, by name.
    var otherRunningApps: [OfferedApp] {
        let placed = Set(variant?.placements.map(\.bundleID) ?? [])
        var seen = Set<String>()
        return runningApps
            .filter { !placed.contains($0.bundleID) && seen.insert($0.bundleID).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func refreshRunningApps() {
        runningApps = hooks.runningApps()
    }
}
