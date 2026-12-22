import CoreGraphics
import Observation
import DeskhandCore

/// Warms the picture through the displays' gamma tables, on top of each display's own calibration curve
/// (read before the first write). macOS resets the tables after a profile change or wake, so the app
/// calls `reapply()` then and every few seconds while the filter is on.
@Observable final class BlueLightFilter {
    typealias Table = (red: [Float], green: [Float], blue: [Float])

    private(set) var error: String?
    @ObservationIgnored private let write: (CGDirectDisplayID, Table) -> Bool
    @ObservationIgnored private let read: (CGDirectDisplayID) -> Table?
    @ObservationIgnored private let restore: () -> Void
    @ObservationIgnored private var settings = DisplaySettings.BlueLight()
    @ObservationIgnored private var displays: [(id: CGDirectDisplayID, key: String)] = []
    /// Display keys that currently carry the filter.
    @ObservationIgnored private var filtered: Set<String> = []
    /// Each display's own curve, taken before the filter touched it.
    @ObservationIgnored private var calibration: [CGDirectDisplayID: Table] = [:]

    init(
        write: @escaping (CGDirectDisplayID, Table) -> Bool = BlueLightFilter.writeLive,
        read: @escaping (CGDirectDisplayID) -> Table? = BlueLightFilter.readLive,
        restore: @escaping () -> Void = { CGDisplayRestoreColorSyncSettings() }
    ) {
        self.write = write
        self.read = read
        self.restore = restore
    }

    func apply(_ settings: DisplaySettings.BlueLight, to displays: [(id: CGDirectDisplayID, key: String)]) {
        self.settings = settings
        self.displays = displays
        let wanted = settings.enabled ? Set(displays.map(\.key)).subtracting(settings.off) : []
        // Only the system can put a display's own colours back, and it does so for every display.
        if !filtered.subtracting(wanted).isEmpty {
            restore()
            calibration = [:]
        }
        filtered = wanted
        if wanted.isEmpty { error = nil }
        reapply()
    }

    func reapply() {
        guard settings.enabled else { return }
        var failed = false
        for display in displays where filtered.contains(display.key) {
            let base = calibration[display.id] ?? read(display.id) ?? BlueLightTable.table(strength: 0)
            calibration[display.id] = base
            failed = !write(display.id, Self.filtered(base, strength: settings.strength)) || failed
        }
        error = failed
            ? String(localized: "The blue light filter could not be applied to a display.", bundle: .module) : nil
    }

    /// Back to the displays' own colours (quit).
    func restoreAll() {
        if !filtered.isEmpty { restore() }
        filtered = []
        calibration = [:]
    }

    /// The calibration curve with green and blue reduced (same factors as `BlueLightTable`).
    static func filtered(_ base: Table, strength: Double) -> Table {
        let factors = BlueLightTable.table(strength: strength, size: 2)
        let green = factors.green[1]
        let blue = factors.blue[1]
        return (base.red, base.green.map { $0 * green }, base.blue.map { $0 * blue })
    }

    nonisolated static func writeLive(_ display: CGDirectDisplayID, _ table: Table) -> Bool {
        CGSetDisplayTransferByTable(display, UInt32(table.red.count), table.red, table.green, table.blue) == .success
    }

    nonisolated static func readLive(_ display: CGDirectDisplayID) -> Table? {
        var red = [CGGammaValue](repeating: 0, count: 256)
        var green = red
        var blue = red
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(display, 256, &red, &green, &blue, &count) == .success, count > 0
        else { return nil }
        let size = Int(count)
        return (Array(red.prefix(size)), Array(green.prefix(size)), Array(blue.prefix(size)))
    }
}
