import CoreGraphics
import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class ModeSwitcherTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("ModeSwitcherTests-\(UUID().uuidString)", isDirectory: true)
    private var applied: [(display: CGDirectDisplayID, mode: Int32, permanent: Bool)] = []
    private var applyWorks = true
    private var now: TimeInterval = 0
    private var ticks: [@MainActor () -> Void] = []

    private lazy var store: SettingsStore = {
        let store = SettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        store.load()
        return store
    }()

    private func mode(_ id: Int32, _ width: Int, _ height: Int) -> DisplayModeInfo {
        DisplayModeInfo(id: id, width: width, height: height, pixelWidth: width * 2, pixelHeight: height * 2,
                        refresh: 120, depth: 10, usable: true, hasNotch: true)
    }

    private func makeDisplay(id: CGDirectDisplayID = 7, serial: UInt32 = 1, current: Int32 = 1,
                             modes: [DisplayModeInfo]? = nil) async -> ManagedDisplay {
        let description = DisplayDescription(
            id: id, key: DisplayKey(vendor: 0x610, model: 0xA05C, serial: serial), name: "Display \(serial)",
            isBuiltIn: true, hasNotch: true, frame: .zero,
            modes: modes ?? [mode(1, 1512, 982), mode(2, 1512, 945), mode(3, 1800, 1169)], currentModeID: current)
        let manager = DisplayManager(source: DisplaySource(list: { [description] }, backend: { _ in nil }),
            store: store)
        await manager.refresh()
        return manager.displays[0]
    }

    private func makeSwitcher() -> ModeSwitcher {
        ModeSwitcher(
            apply: { [unowned self] display, mode, permanent in
                applied.append((display, mode, permanent))
                return applyWorks
            },
            store: store,
            now: { [unowned self] in now },
            schedule: { [unowned self] _, work in ticks.append(work) })
    }

    private func advance(to time: TimeInterval) {
        now = time
        let work = ticks
        ticks = []
        work.forEach { $0() }
    }

    @Test func revertsAfterDelay() async {
        let display = await makeDisplay()
        let switcher = makeSwitcher()
        switcher.switchMode(to: display.modes[2], on: display)
        #expect(applied.map(\.mode) == [3])
        #expect(applied.first?.permanent == false)  // the system undoes it if the app dies
        #expect(store.settings.displays.pendingRevert?.modeNumber == 1)
        advance(to: 5)
        #expect(switcher.countdown?.secondsLeft == 10)
        advance(to: 15)
        #expect(applied.map(\.mode) == [3, 1])
        #expect(switcher.countdown == nil)
        #expect(store.settings.displays.pendingRevert == nil)
    }

    @Test func keepMakesItPermanent() async {
        let display = await makeDisplay()
        let switcher = makeSwitcher()
        switcher.switchMode(to: display.modes[2], on: display)
        switcher.keep()
        advance(to: 20)
        #expect(applied.map(\.mode) == [3, 3])
        #expect(applied.last?.permanent == true)
        #expect(store.settings.displays.pendingRevert == nil)
    }

    @Test func secondSwitchKeepsTheOriginalForRevert() async {
        let display = await makeDisplay()
        let switcher = makeSwitcher()
        switcher.switchMode(to: display.modes[2], on: display)
        switcher.switchMode(to: display.modes[1], on: display)
        switcher.revert()
        #expect(applied.map(\.mode) == [3, 2, 1])
    }

    @Test func anotherDisplayCannotSwitchDuringACountdown() async {
        let first = await makeDisplay(id: 7, serial: 1)
        let second = await makeDisplay(id: 8, serial: 2)
        let switcher = makeSwitcher()
        switcher.switchMode(to: first.modes[2], on: first)
        switcher.switchMode(to: second.modes[2], on: second)
        #expect(applied.map(\.display) == [7])
        #expect(switcher.error != nil)
        #expect(switcher.countdown?.displayKey == first.key.id)
    }

    @Test func revertSurvivesTheDisplayDroppingOut() async {
        let display = await makeDisplay()
        let switcher = makeSwitcher()
        switcher.switchMode(to: display.modes[2], on: display)
        switcher.displaysChanged([])
        #expect(switcher.countdown == nil)
        #expect(store.settings.displays.pendingRevert != nil)
        advance(to: 30)
        #expect(applied.map(\.mode) == [3])  // nothing to revert while it is gone
        let back = await makeDisplay(id: 9, current: 3)  // relinked under a new id
        switcher.displaysChanged([back])
        #expect(applied.last?.display == 9)
        #expect(applied.last?.mode == 1)
        #expect(store.settings.displays.pendingRevert == nil)
    }

    @Test func failedRevertKeepsTheSafetyNetAndSaysSo() async {
        let display = await makeDisplay()
        let switcher = makeSwitcher()
        switcher.switchMode(to: display.modes[2], on: display)
        applyWorks = false
        switcher.revert()
        #expect(switcher.error != nil)
        #expect(store.settings.displays.pendingRevert != nil)
        applyWorks = true
        switcher.displaysChanged([display])
        #expect(store.settings.displays.pendingRevert == nil)
    }

    @Test func pendingRevertIsAppliedAtLaunchByDescription() async {
        // The 1512×982 mode is now number 5.
        let display = await makeDisplay(current: 3, modes: [mode(5, 1512, 982), mode(3, 1800, 1169)])
        var settings = store.settings
        settings.displays.pendingRevert = .init(display: display.key.id, modeNumber: 1, mode: mode(1, 1512, 982))
        try? store.save(settings)
        makeSwitcher().launchCheck([display])
        #expect(applied.map(\.mode) == [5])
        #expect(applied.last?.permanent == true)
        #expect(store.settings.displays.pendingRevert == nil)
    }

    @Test func launchCheckWaitsForTheDisplay() async {
        var settings = store.settings
        settings.displays.pendingRevert = .init(display: "610-a05c-1", modeNumber: 1, mode: mode(1, 1512, 982))
        try? store.save(settings)
        let switcher = makeSwitcher()
        switcher.launchCheck([])
        #expect(store.settings.displays.pendingRevert != nil)
        let display = await makeDisplay(current: 3)
        switcher.displaysChanged([display])
        #expect(applied.map(\.mode) == [1])
    }

    @Test func notchSwitchPicksThePartner() async {
        let display = await makeDisplay(current: 1)
        let switcher = makeSwitcher()
        #expect(switcher.switchNotch(on: display))
        #expect(applied.map(\.mode) == [2])
        #expect(switcher.countdown != nil)
    }

    @Test func revertDelayFollowsTheSetting() async {
        var settings = store.settings
        settings.displays.revertDelay = 30
        try? store.save(settings)
        let display = await makeDisplay()
        let switcher = makeSwitcher()
        switcher.switchMode(to: display.modes[2], on: display)
        advance(to: 16)
        #expect(switcher.countdown?.secondsLeft == 14)
    }
}
