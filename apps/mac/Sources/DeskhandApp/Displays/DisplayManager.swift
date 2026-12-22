import AppKit
import Observation
import DeskhandCore

/// Hardware brightness of one display (DisplayServices or DDC).
protocol BrightnessBackend: AnyObject {
    func read() async -> Double?
    /// Fire and forget; a failure shows in `error`.
    func write(_ value: Double)
    var error: String? { get }
}

extension DDCChannel: BrightnessBackend {
    func read() async -> Double? { await readBrightness() }
    func write(_ value: Double) { setBrightness(value) }
    var error: String? { lastError }
}

/// A display as the system reports it.
struct DisplayDescription {
    let id: CGDirectDisplayID
    let key: DisplayKey
    let name: String
    let isBuiltIn: Bool
    let hasNotch: Bool
    /// AppKit screen coordinates.
    let frame: CGRect
    let modes: [DisplayModeInfo]
    let currentModeID: Int32?
    /// Which of several monitors of the same model this is (left to right); DDC needs it.
    var sameModelIndex = 0
}

/// Where displays come from; tests pass fakes, the app uses `.live`.
struct DisplaySource {
    var list: () -> [DisplayDescription]
    var backend: (DisplayDescription) -> BrightnessBackend?
}

@Observable final class ManagedDisplay: Identifiable {
    private(set) var id: CGDirectDisplayID
    let key: DisplayKey
    private(set) var name: String
    let isBuiltIn: Bool
    let hasNotch: Bool
    private(set) var frame: CGRect
    var brightness: Double = 0.5
    /// Why brightness cannot be changed here, if it cannot.
    private(set) var brightnessUnavailable: String?
    private(set) var modes: [DisplayModeInfo]
    private(set) var currentModeID: Int32?
    @ObservationIgnored fileprivate(set) var backend: BrightnessBackend?

    fileprivate init(_ description: DisplayDescription) {
        id = description.id
        key = description.key
        name = description.name
        isBuiltIn = description.isBuiltIn
        hasNotch = description.hasNotch
        frame = description.frame
        modes = description.modes
        currentModeID = description.currentModeID
    }

    var currentMode: DisplayModeInfo? { modes.first { $0.id == currentModeID } }
    var brightnessError: String? { brightnessUnavailable ?? backend?.error }

    fileprivate func update(_ description: DisplayDescription) {
        id = description.id
        name = description.name
        frame = description.frame
        modes = description.modes
        currentModeID = description.currentModeID
    }

    fileprivate func attach(_ backend: BrightnessBackend?) {
        self.backend = backend
        brightnessUnavailable = backend == nil
            ? String(localized: "Brightness cannot be changed on this display.", bundle: .module) : nil
    }
}

/// The connected displays and their brightness, linked (one value for all) or separate.
@Observable final class DisplayManager {
    private(set) var displays: [ManagedDisplay] = []
    @ObservationIgnored private let source: DisplaySource
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var refreshAgain = false

    init(source: DisplaySource, store: SettingsStore) {
        self.source = source
        self.store = store
    }

    var linked: Bool { store.settings.displays.linkBrightness }

    /// Re-reads the displays (after a reconfiguration or wake), keeping the objects of displays that stay.
    /// Brightness is read only for new displays and on wake (`rebuildBackends`), so a refresh during a
    /// slider drag does not snap it back. Overlapping calls fold into one more pass.
    func refresh(rebuildBackends: Bool = false) async {
        if refreshing {
            refreshAgain = true
            return
        }
        refreshing = true
        defer { refreshing = false }
        var rebuild = rebuildBackends
        repeat {
            refreshAgain = false
            await refreshOnce(rebuildBackends: rebuild)
            rebuild = false
        } while refreshAgain
    }

    private func refreshOnce(rebuildBackends: Bool) async {
        // Built-in first, then as the monitors stand on the desk (left to right).
        let descriptions = source.list().sorted { lhs, rhs in
            if lhs.isBuiltIn != rhs.isBuiltIn { return lhs.isBuiltIn }
            if lhs.frame.minX != rhs.frame.minX { return lhs.frame.minX < rhs.frame.minX }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        var next: [ManagedDisplay] = []
        var toRead: [ManagedDisplay] = []
        for description in descriptions {
            // By id first: two identical monitors can share a key.
            let unused = { (display: ManagedDisplay) in !next.contains { $0 === display } }
            let existing = displays.first { $0.id == description.id && unused($0) }
                ?? displays.first { $0.key == description.key && unused($0) }
            if let existing {
                let relinked = existing.id != description.id
                existing.update(description)
                // A stale DDC service after sleep, a relink or repeated failures: make a new one.
                if rebuildBackends || relinked || existing.backend?.error != nil {
                    existing.attach(source.backend(description))
                    toRead.append(existing)
                }
                next.append(existing)
            } else {
                let display = ManagedDisplay(description)
                display.attach(source.backend(description))
                next.append(display)
                toRead.append(display)
            }
        }
        displays = next
        for display in toRead {
            if let value = await display.backend?.read() { display.brightness = value }
        }
    }

    func display(with id: CGDirectDisplayID) -> ManagedDisplay? {
        displays.first { $0.id == id }
    }

    // MARK: Brightness

    /// Linked, every display takes the value (the sliders show the same number and move as
    /// one; a display that stood elsewhere joins at the first move).
    func setBrightness(_ value: Double, for display: ManagedDisplay) {
        guard linked else { return write(value, to: display) }
        setAll(value)
    }

    private func setAll(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        for display in displays { write(clamped, to: display) }
    }

    func setLinked(_ on: Bool) {
        var settings = store.settings
        settings.displays.linkBrightness = on
        try? store.save(settings)
    }

    /// A brightness key: linked → every display, from the value of the one under the pointer; "all displays" →
    /// each from its own value; else only the one under the pointer.
    /// Returns the displays that changed; empty means nothing could change (the key goes to macOS).
    @discardableResult
    func stepBrightness(up: Bool, fine: Bool, at pointer: CGPoint) -> [ManagedDisplay] {
        let adjustable = displays.filter { $0.backend != nil }
        // The menu bar edge (maxY) belongs to the display too.
        let underPointer = adjustable.first { $0.frame.insetBy(dx: -1, dy: -1).contains(pointer) }
        if linked, let base = underPointer ?? adjustable.first {
            setAll(BrightnessLink.step(base.brightness, up: up, fine: fine))
            return adjustable
        }
        let targets = store.settings.displays.keysTarget == .all ? adjustable : underPointer.map { [$0] } ?? []
        for display in targets {
            write(BrightnessLink.step(display.brightness, up: up, fine: fine), to: display)
        }
        return targets
    }

    private func write(_ value: Double, to display: ManagedDisplay) {
        guard let backend = display.backend else { return }
        display.brightness = value
        backend.write(value)
    }
}
