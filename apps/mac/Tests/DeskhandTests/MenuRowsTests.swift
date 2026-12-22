import AppKit
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class MenuRowsTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("MenuRowsTests-\(UUID().uuidString)", isDirectory: true)

    private lazy var store: SettingsStore = {
        let store = SettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        store.load()
        return store
    }()

    private func makeModel(displays count: Int) async -> DisplaysPageModel {
        let mode = DisplayModeInfo(id: 1, width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964,
                                   refresh: 120, depth: 10, usable: true, hasNotch: true)
        let descriptions = (0..<count).map { index in
            DisplayDescription(
                id: CGDirectDisplayID(index + 1),
                key: DisplayKey(vendor: 0x610, model: 0xA05C, serial: UInt32(index + 1)),
                name: index == 0 ? "Built-in" : "PA278CGV", isBuiltIn: index == 0, hasNotch: index == 0,
                frame: .zero, modes: [mode], currentModeID: 1)
        }
        let manager = DisplayManager(source: DisplaySource(list: { descriptions }, backend: { _ in nil }),
            store: store)
        await manager.refresh()
        return DisplaysPageModel(
            store: store, manager: manager,
            switcher: ModeSwitcher(apply: { _, _, _ in true }, store: store, schedule: { _, _ in }),
            presets: PresetController(source: PresetSource(
                list: { _ in [] }, active: { _ in nil }, activate: { _, _ in false })),
            hooks: .init())
    }

    /// With "Link brightness" on, dragging one capsule changed the other displays but
    /// their capsules stood still.
    @Test func linkedCapsulesMoveTogether() async {
        let backends: [CGDirectDisplayID: FakeBrightness] = [1: FakeBrightness(0.6), 2: FakeBrightness(0.4)]
        let mode = DisplayModeInfo(id: 1, width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964,
                                   refresh: 120, depth: 10, usable: true, hasNotch: false)
        let descriptions = [1, 2].map { index in
            DisplayDescription(
                id: CGDirectDisplayID(index), key: DisplayKey(vendor: 1, model: 1, serial: UInt32(index)),
                name: "Display \(index)", isBuiltIn: index == 1, hasNotch: false,
                frame: CGRect(x: CGFloat(index) * 1000, y: 0, width: 1000, height: 800), modes: [mode],
                currentModeID: 1)
        }
        let manager = DisplayManager(
            source: DisplaySource(list: { descriptions }, backend: { backends[$0.id] }), store: store)
        await manager.refresh()
        let model = DisplaysPageModel(
            store: store, manager: manager,
            switcher: ModeSwitcher(apply: { _, _, _ in true }, store: store, schedule: { _, _ in }),
            presets: PresetController(source: PresetSource(
                list: { _ in [] }, active: { _ in nil }, activate: { _, _ in false })),
            hooks: .init())
        model.setLinked(true)
        let capsules = DisplayMenu(model: model).items().compactMap { $0.view as? MenuCapsuleSlider }
        let (first, second) = (capsules[0], capsules[1])
        #expect(first.value == 0.6 && second.value == 0.4)

        // The first display is dragged to a half: the second one shows and gets the same value.
        let rect = first.capsuleRect
        first.track(x: rect.minX + rect.width * 0.5)
        #expect(second.value == 0.5)
        #expect(backends[2]!.value == 0.5)
        second.track(x: rect.minX + rect.width * 0.25)
        #expect(first.value == 0.25)
        #expect(backends[1]!.value == 0.25)

        // Unlinked, each capsule is its own again.
        model.setLinked(false)
        let separate = DisplayMenu(model: model).items().compactMap { $0.view as? MenuCapsuleSlider }
        separate[0].track(x: rect.minX + rect.width * 0.9)
        #expect(separate[1].value == 0.25)
    }

    @Test func capsuleMathClampsAndScales() {
        #expect(CapsuleMath.value(at: 50, width: 200) == 0.25)
        #expect(CapsuleMath.value(at: -5, width: 200) == 0)
        #expect(CapsuleMath.value(at: 250, width: 200) == 1)
        #expect(CapsuleMath.value(at: 10, width: 0) == 0)
    }

    @Test func capsuleTracksClicksWithinItsInsets() {
        var changes: [Double] = []
        let capsule = MenuCapsuleSlider(value: 0.5, symbol: "sun.max.fill", tint: nil, isEnabled: true) {
            changes.append($0)
        }
        let rect = capsule.capsuleRect
        capsule.track(x: rect.minX + rect.width / 4)
        #expect(changes == [0.25])
        #expect(capsule.value == 0.25)
        #expect(capsule.autoresizingMask.contains(.width))
    }

    @Test func disabledCapsuleIgnoresClicks() {
        var changes: [Double] = []
        let capsule = MenuCapsuleSlider(value: 0.5, symbol: "moon.fill", tint: .systemOrange, isEnabled: false) {
            changes.append($0)
        }
        capsule.track(x: 10)
        #expect(changes.isEmpty)
        #expect(capsule.value == 0.5)
        capsule.isEnabled = true
        capsule.track(x: capsule.capsuleRect.maxX)
        #expect(changes == [1])
    }

    @Test func displayMenuOrderForOneDisplay() async throws {
        let model = await makeModel(displays: 1)
        let items = DisplayMenu(model: model).items()
        // No brightness backend here, so the capsule is off and the reason sits under it.
        #expect(items.map(\.title) == [
            "Built-in", "Brightness", "Brightness cannot be changed on this display.", "Mode\t1512 × 982 · ProMotion",
            "All displays", "Blue light filter", "Filter strength"
        ])
        #expect((items[1].view as? MenuCapsuleSlider)?.isEnabled == false)
        let mode = try #require(items.first { $0.submenu != nil })
        #expect(mode.image != nil)
        #expect(items.contains { $0.isSectionHeader && $0.title == "All displays" })
        #expect(!items.contains { $0.title == "Link brightness" })
        #expect(items.last?.view is MenuCapsuleSlider)
    }

    @Test func linkBrightnessOnlyWithTwoDisplays() async {
        let model = await makeModel(displays: 2)
        let items = DisplayMenu(model: model).items()
        #expect(items.contains { $0.title == "Link brightness" })
        #expect(items.filter { $0.submenu != nil }.count == 2)
    }

    @Test func noDisplaysNoSection() async {
        let model = await makeModel(displays: 0)
        #expect(DisplayMenu(model: model).items().isEmpty)
    }

    @Test func clickingTheRowFlipsTheSwitch() {
        var changes: [Bool] = []
        let row = MenuSwitchRowView(title: "Link brightness", symbol: "link", isOn: false) { changes.append($0) }
        row.flip()
        #expect(row.isOn)
        row.flip()
        #expect(!row.isOn)
        #expect(changes == [true, false])
        #expect(row.autoresizingMask.contains(.width))
    }

    @Test func turningTheFilterOnWakesItsCapsule() async throws {
        let model = await makeModel(displays: 1)
        model.setBlueLight(false)
        let items = DisplayMenu(model: model).items()
        let row = try #require(items.first { $0.title == "Blue light filter" }?.view as? MenuSwitchRowView)
        let capsule = try #require(items.last?.view as? MenuCapsuleSlider)
        #expect(!capsule.isEnabled)
        row.flip()
        #expect(capsule.isEnabled)
        #expect(model.settings.blueLight.enabled)
    }
}
