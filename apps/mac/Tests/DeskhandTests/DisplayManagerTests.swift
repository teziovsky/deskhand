import CoreGraphics
import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor final class FakeBrightness: BrightnessBackend {
    var value: Double
    var writes: [Double] = []
    var error: String?

    init(_ value: Double) {
        self.value = value
    }

    func read() async -> Double? { value }

    func write(_ value: Double) {
        writes.append(value)
        self.value = value
    }
}

@MainActor @Suite final class DisplayManagerTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DisplayManagerTests-\(UUID().uuidString)", isDirectory: true)
    private var listed: [DisplayDescription] = []
    private var backends: [CGDirectDisplayID: FakeBrightness] = [:]

    private lazy var store: SettingsStore = {
        let store = SettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        store.load()
        return store
    }()

    private func display(_ id: CGDirectDisplayID, _ name: String, builtIn: Bool = false, x: CGFloat = 0,
                         brightness: Double = 0.5) -> DisplayDescription {
        backends[id] = FakeBrightness(brightness)
        return DisplayDescription(
            id: id, key: DisplayKey(vendor: 1, model: id, serial: 0), name: name, isBuiltIn: builtIn, hasNotch: builtIn,
            frame: CGRect(x: x, y: 0, width: 1000, height: 800), modes: [], currentModeID: nil)
    }

    private func makeManager() async -> DisplayManager {
        let manager = DisplayManager(
            source: DisplaySource(
                list: { [unowned self] in listed },
                backend: { [unowned self] in backends[$0.id] }),
            store: store)
        await manager.refresh()
        return manager
    }

    @Test func builtInFirst() async {
        listed = [display(2, "PA278CGV", x: 1000), display(1, "Built-in Display", builtIn: true)]
        let manager = await makeManager()
        #expect(manager.displays.map(\.name) == ["Built-in Display", "PA278CGV"])
        #expect(manager.displays.first?.brightness == 0.5)
    }

    @Test func displaysFollowReconfiguration() async {
        listed = [display(1, "Built-in Display", builtIn: true), display(2, "PA278CGV", x: 1000)]
        let manager = await makeManager()
        let builtIn = manager.displays[0]
        listed = [listed[0]]
        await manager.refresh()
        #expect(manager.displays.map(\.name) == ["Built-in Display"])
        #expect(manager.displays[0] === builtIn)
    }

    @Test func separateSliderMovesOne() async {
        listed = [display(1, "Built-in Display", builtIn: true), display(2, "PA278CGV", x: 1000)]
        let manager = await makeManager()
        manager.setBrightness(0.8, for: manager.displays[1])
        #expect(backends[2]?.writes == [0.8])
        #expect(backends[1]?.writes.isEmpty == true)
    }

    @Test func linkedSliderMovesAll() async {
        listed = [display(1, "Built-in Display", builtIn: true, brightness: 0.6), display(2, "PA278CGV", x: 1000,
            brightness: 0.4)]
        let manager = await makeManager()
        manager.setLinked(true)
        // Linking alone changes nothing; the first move brings every display to the moved one's value.
        #expect(backends[1]!.writes.isEmpty && backends[2]!.writes.isEmpty)
        manager.setBrightness(0.61, for: manager.displays[0])
        #expect(backends[1]!.value == 0.61)
        #expect(backends[2]!.value == 0.61)
        #expect(manager.displays.map(\.brightness) == [0.61, 0.61])
        manager.setBrightness(0.2, for: manager.displays[1])
        #expect(backends[1]!.value == 0.2 && backends[2]!.value == 0.2)
        #expect(store.settings.displays.linkBrightness)
    }

    @Test func keysChangeDisplayUnderPointer() async {
        listed = [display(1, "Built-in Display", builtIn: true), display(2, "PA278CGV", x: 1000)]
        let manager = await makeManager()
        let changed = manager.stepBrightness(up: true, fine: false, at: CGPoint(x: 1500, y: 100))
        #expect(changed.map(\.name) == ["PA278CGV"])
        #expect(backends[2]?.writes == [0.5625])
        #expect(backends[1]?.writes.isEmpty == true)
    }

    @Test func keysChangeAllWhenTargetAll() async {
        var settings = store.settings
        settings.displays.keysTarget = .all
        try? store.save(settings)
        listed = [display(1, "Built-in Display", builtIn: true), display(2, "PA278CGV", x: 1000)]
        let manager = await makeManager()
        let changed = manager.stepBrightness(up: false, fine: false, at: .zero)
        #expect(changed.count == 2)
        #expect(backends[1]?.writes == [0.4375])
        #expect(backends[2]?.writes == [0.4375])
    }

    @Test func missingBackendShowsReason() async {
        listed = [display(1, "Built-in Display", builtIn: true)]
        backends = [:]
        let manager = await makeManager()
        #expect(manager.displays[0].brightnessUnavailable != nil)
    }

    /// Linked keys: every display goes to one step from the display under the pointer.
    @Test func linkedKeysBringEveryDisplayToTheSameStep() async {
        listed = [display(1, "Built-in Display", builtIn: true, brightness: 0.2), display(2, "PA278CGV", x: 1000,
            brightness: 0.8)]
        let manager = await makeManager()
        manager.setLinked(true)
        let changed = manager.stepBrightness(up: true, fine: false, at: CGPoint(x: 1500, y: 100))
        #expect(changed.count == 2)
        #expect(backends[1]!.value == 0.8125 && backends[2]!.value == 0.8125)
        manager.stepBrightness(up: false, fine: false, at: .zero)
        #expect(backends[1]!.value == 0.75 && backends[2]!.value == 0.75)
    }

    @Test func keysPassThroughWhenNothingCanChange() async {
        listed = [display(1, "Built-in Display", builtIn: true)]
        backends = [:]
        let manager = await makeManager()
        #expect(manager.stepBrightness(up: true, fine: false, at: CGPoint(x: 10, y: 10)).isEmpty)
    }

    @Test func pointerOnTheTopEdgeCounts() async {
        listed = [display(1, "Built-in Display", builtIn: true)]
        let manager = await makeManager()
        #expect(manager.stepBrightness(up: true, fine: false, at: CGPoint(x: 10, y: 800)).count == 1)
    }

    @Test func identicalMonitorsStaySeparate() async {
        var first = display(2, "PA278CGV", x: 1000)
        var second = display(3, "PA278CGV", x: 2000)
        first = DisplayDescription(id: 2, key: DisplayKey(vendor: 1, model: 9, serial: 0), name: first.name,
            isBuiltIn: false, hasNotch: false, frame: first.frame, modes: [], currentModeID: nil)
        second = DisplayDescription(id: 3, key: DisplayKey(vendor: 1, model: 9, serial: 0), name: second.name,
            isBuiltIn: false, hasNotch: false, frame: second.frame, modes: [], currentModeID: nil)
        listed = [first, second]
        let manager = await makeManager()
        await manager.refresh()
        #expect(manager.displays.map(\.id) == [2, 3])
    }

    @Test func wakeRebuildsBackends() async {
        listed = [display(1, "Built-in Display", builtIn: true)]
        var made = 0
        let manager = DisplayManager(
            source: DisplaySource(list: { [unowned self] in listed }, backend: { [unowned self] in
                made += 1
                return backends[$0.id]
            }),
            store: store)
        await manager.refresh()
        await manager.refresh()
        #expect(made == 1)
        await manager.refresh(rebuildBackends: true)
        #expect(made == 2)
    }

    @Test func externalDisplaysInScreenOrder() async {
        listed = [display(3, "PA278CGRV", x: 2000), display(2, "PA278CGV", x: 1000),
                  display(1, "Built-in Display", builtIn: true, x: 3000)]
        let manager = await makeManager()
        #expect(manager.displays.map(\.name) == ["Built-in Display", "PA278CGV", "PA278CGRV"])
    }
}
