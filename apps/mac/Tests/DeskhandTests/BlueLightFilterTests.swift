import CoreGraphics
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class BlueLightFilterTests {
    private var written: [CGDirectDisplayID] = []
    private var restores = 0

    private var tables: [BlueLightFilter.Table] = []
    private var writeWorks = true
    private var calibration: BlueLightFilter.Table?

    private func makeFilter() -> BlueLightFilter {
        BlueLightFilter(
            write: { [unowned self] id, table in
                written.append(id)
                tables.append(table)
                return writeWorks
            },
            read: { [unowned self] _ in calibration },
            restore: { [unowned self] in restores += 1 })
    }

    @Test func theDisplaysCalibrationIsKept() {
        calibration = (red: [0, 0.9], green: [0, 0.8], blue: [0, 0.7])
        let filter = makeFilter()
        filter.apply(.init(enabled: true, strength: 0.5, off: ["b"]), to: displays)
        let table = tables.last!
        #expect(table.red == [0, 0.9])
        #expect(abs(Double(table.green[1]) - 0.8 * 0.85) < 1e-6)
        #expect(abs(Double(table.blue[1]) - 0.7 * 0.55) < 1e-6)
    }

    @Test func writeFailureIsReported() {
        writeWorks = false
        let filter = makeFilter()
        filter.apply(.init(enabled: true), to: displays)
        #expect(filter.error != nil)
        writeWorks = true
        filter.reapply()
        #expect(filter.error == nil)
    }

    private let displays: [(id: CGDirectDisplayID, key: String)] = [(1, "a"), (2, "b")]

    @Test func filterWritesOnlyEnabledDisplays() {
        let filter = makeFilter()
        filter.apply(.init(enabled: true, strength: 0.65, off: ["b"]), to: displays)
        #expect(written == [1])
    }

    @Test func turningOffRestores() {
        let filter = makeFilter()
        filter.apply(.init(enabled: true), to: displays)
        filter.apply(.init(enabled: false), to: displays)
        #expect(restores == 1)
        filter.apply(.init(enabled: false), to: displays)
        #expect(restores == 1)
    }

    @Test func switchingOneDisplayOffRestoresItsColours() {
        let filter = makeFilter()
        filter.apply(.init(enabled: true), to: displays)
        written = []
        filter.apply(.init(enabled: true, off: ["a"]), to: displays)
        #expect(restores == 1)
        #expect(written == [2])
    }

    @Test func filterReappliesAfterReconfiguration() {
        let filter = makeFilter()
        filter.apply(.init(enabled: true), to: displays)
        written = []
        filter.reapply()
        #expect(written == [1, 2])
        #expect(restores == 0)
    }
}

@MainActor @Suite struct PresetControllerTests {
    @Test func listsAndActivates() {
        var active = "Apple XDR Display (P3-1600 nits)"
        let controller = PresetController(source: PresetSource(
            list: { _ in ["Apple XDR Display (P3-1600 nits)", "Photography (P3-D65)"] },
            active: { _ in active },
            activate: { _, name in
                active = name
                return true
            }))
        #expect(controller.presets(for: 1).count == 2)
        #expect(controller.activate("Photography (P3-D65)", on: 1))
        #expect(controller.active(for: 1) == "Photography (P3-D65)")
    }
}
