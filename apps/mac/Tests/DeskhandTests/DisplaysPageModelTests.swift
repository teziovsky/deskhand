import CoreGraphics
import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class DisplaysPageModelTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DisplaysPageModelTests-\(UUID().uuidString)", isDirectory: true)
    private var changes: [DisplaySettings] = []
    private var applied: [Int32] = []

    private lazy var store: SettingsStore = {
        let store = SettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        store.load()
        return store
    }()

    private func mode(_ id: Int32, _ width: Int, _ height: Int, refresh: Int = 120) -> DisplayModeInfo {
        DisplayModeInfo(id: id, width: width, height: height, pixelWidth: width * 2, pixelHeight: height * 2,
                        refresh: refresh, depth: 10, usable: true, hasNotch: true)
    }

    private func makeModel() async -> DisplaysPageModel {
        let description = DisplayDescription(
            id: 1, key: DisplayKey(vendor: 0x610, model: 0xA05C, serial: 1), name: "Built-in", isBuiltIn: true,
            hasNotch: true, frame: .zero,
            modes: [mode(1, 1512, 982), mode(2, 1512, 945), mode(3, 1800, 1169), mode(4, 1800, 1169, refresh: 60)],
            currentModeID: 1)
        let manager = DisplayManager(source: DisplaySource(list: { [description] }, backend: { _ in nil }),
            store: store)
        await manager.refresh()
        let switcher = ModeSwitcher(
            apply: { [unowned self] _, mode, _ in
                applied.append(mode)
                return true
            },
            store: store, schedule: { _, _ in })
        return DisplaysPageModel(
            store: store, manager: manager, switcher: switcher,
            presets: PresetController(source: PresetSource(
                list: { _ in [] }, active: { _ in nil }, activate: { _, _ in false })),
            hooks: .init(settingsChanged: { [unowned self] in changes.append($0) }))
    }

    @Test func filterChipsSaveForThatDisplay() async {
        let model = await makeModel()
        let display = model.manager.displays[0]
        #expect(model.modes(for: display).map(\.id) == [3, 1])
        var filter = model.filter(for: display)
        filter.refreshRates.insert(60)
        model.setFilter(filter, for: display)
        #expect(model.modes(for: display).map(\.id) == [3, 4, 1])
        #expect(store.settings.displays.filters[display.key.id]?.refreshRates == [60, 120])
        #expect(model.chipRefreshRates(for: display) == [120, 60])
    }

    /// Reload: the page and the filter take what the file says, and a later change builds on it.
    @Test func refreshFollowsTheStore() async throws {
        let model = await makeModel()
        var reloaded = store.settings
        reloaded.displays.blueLight = .init(enabled: true, strength: 0.3)
        reloaded.displays.showOverlay = false
        try store.save(reloaded)
        changes = []

        model.refresh()

        #expect(model.settings.blueLight.strength == 0.3)
        #expect(changes.last?.blueLight.enabled == true)
        model.setRevertDelay(30)
        #expect(store.settings.displays.showOverlay == false)
        #expect(store.settings.displays.blueLight.strength == 0.3)
    }

    @Test func aFailedSaveShowsOnThePage() async throws {
        let model = await makeModel()
        // A folder where the file should be: the write fails.
        try? FileManager.default.removeItem(at: store.fileURL)
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
        model.setShowOverlay(false)
        #expect(model.saveError != nil)
        try FileManager.default.removeItem(at: store.fileURL)
        model.setShowOverlay(false)
        #expect(model.saveError == nil)
    }

    @Test func revertDelayOptions() async {
        let model = await makeModel()
        #expect(DisplaysPageModel.revertDelays == [15, 30])
        model.setRevertDelay(30)
        #expect(store.settings.displays.revertDelay == 30)
    }

    @Test func blueLightChangesReachTheHook() async {
        let model = await makeModel()
        model.setBlueLight(true)
        model.setStrength(0.5)
        model.setBlueLight(false, for: model.manager.displays[0])
        #expect(changes.count == 3)
        #expect(changes.last?.blueLight == .init(enabled: true, strength: 0.5, off: [model.manager.displays[0].key.id]))
    }

    @Test func notchSwitchUsesThePartnerMode() async {
        let model = await makeModel()
        let display = model.manager.displays[0]
        #expect(model.usesNotchArea(display))
        model.setUsesNotchArea(false, on: display)
        #expect(applied == [2])
    }

    @Test func drillInAndBack() async {
        let model = await makeModel()
        let key = model.manager.displays[0].key.id
        model.navigate(to: [key])
        #expect(model.canGoBack)
        model.goBack()
        #expect(model.path.isEmpty)
        #expect(model.canGoForward)
        model.goForward()
        #expect(model.path == [key])
    }
}
