import Foundation

/// Identifies a monitor across reconnects (a `CGDirectDisplayID` can change).
public struct DisplayKey: Codable, Hashable, Sendable {
    public var vendor: UInt32
    public var model: UInt32
    public var serial: UInt32

    public init(vendor: UInt32, model: UInt32, serial: UInt32) {
        self.vendor = vendor
        self.model = model
        self.serial = serial
    }

    /// Settings key, e.g. "610-a05c-0".
    public var id: String {
        [vendor, model, serial].map { String($0, radix: 16) }.joined(separator: "-")
    }
}

/// Which display the brightness keys change when brightness is not linked.
public enum KeysTarget: String, Codable, Sendable, CaseIterable {
    case pointer, all
}

/// The modes a display's mode list shows.
public struct ModeFilter: Codable, Equatable, Sendable {
    public enum Aspect: String, Codable, Sendable, CaseIterable {
        /// `other`: any ratio that is none of these (ultrawide, 4:3, 5:4, …).
        case wide16x9, wide16x10, notch, other
    }

    public var aspects: Set<Aspect>
    public var refreshRates: Set<Int>
    public var depths: Set<Int>
    public var hiDPI: Bool
    public var loDPI: Bool

    public init(aspects: Set<Aspect>, refreshRates: Set<Int>, depths: Set<Int>, hiDPI: Bool, loDPI: Bool) {
        self.aspects = aspects
        self.refreshRates = refreshRates
        self.depths = depths
        self.hiDPI = hiDPI
        self.loDPI = loDPI
    }

    /// What any display shows by default: its native ratio, its fastest refresh, its deepest colour; HiDPI,
    /// and LoDPI too on external displays (e.g. 16:9 · 144 Hz · 10-bit · Hi+LoDPI on one, and
    /// notch · 120 Hz · 10-bit · HiDPI on a MacBook's own).
    public static func defaults(for modes: [DisplayModeInfo], builtIn: Bool) -> ModeFilter {
        let native = modes.max { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }
        return ModeFilter(
            aspects: [native?.aspect ?? .other], refreshRates: Set(modes.map(\.refresh).max().map { [$0] } ?? []),
            depths: Set(modes.map(\.depth).max().map { [$0] } ?? []), hiDPI: true, loDPI: !builtIn)
    }
}

public struct DisplaySettings: Codable, Equatable, Sendable {
    public struct BlueLight: Codable, Equatable, Sendable {
        public var enabled: Bool
        /// 0…1.
        public var strength: Double
        /// Display keys the filter is switched off for.
        public var off: Set<String>

        public init(enabled: Bool = false, strength: Double = 0.65, off: Set<String> = []) {
            self.enabled = enabled
            self.strength = strength
            self.off = off
        }

        private enum CodingKeys: String, CodingKey { case enabled, strength, off }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let defaults = BlueLight()
            enabled = container.lenient(Bool.self, forKey: .enabled) ?? defaults.enabled
            strength = container.lenient(Double.self, forKey: .strength) ?? defaults.strength
            off = Set(container.lenientArray(String.self, forKey: .off) ?? [])
        }
    }

    /// The mode to go back to if the app quit or crashed during a mode change countdown. The mode is
    /// described as well as numbered: mode numbers can shift after a replug or a macOS update.
    public struct PendingRevert: Codable, Equatable, Sendable {
        public var display: String
        public var modeNumber: Int32
        public var width: Int?
        public var height: Int?
        public var refresh: Int?
        public var depth: Int?
        public var hiDPI: Bool?

        public init(display: String, modeNumber: Int32, mode: DisplayModeInfo? = nil) {
            self.display = display
            self.modeNumber = modeNumber
            width = mode?.width
            height = mode?.height
            refresh = mode?.refresh
            depth = mode?.depth
            hiDPI = mode?.hiDPI
        }

        /// The mode in today's list: by description when there is one, else by number.
        public func resolve(in modes: [DisplayModeInfo]) -> DisplayModeInfo? {
            guard let width, let height, let refresh, let depth, let hiDPI else {
                return modes.first { $0.id == modeNumber }
            }
            let matches = modes.filter {
                $0.width == width && $0.height == height && $0.refresh == refresh && $0.depth == depth
                    && $0.hiDPI == hiDPI
            }
            return matches.first { $0.id == modeNumber } ?? matches.first
        }
    }

    /// The Displays module as a whole (off: brightness keys, filter and menu cards stop).
    public var enabled = true
    public var linkBrightness = false
    public var keysTarget = KeysTarget.pointer
    public var showOverlay = true
    public var blueLight = BlueLight()
    /// Per display key; a missing entry uses `ModeFilter.defaults`.
    public var filters: [String: ModeFilter] = [:]
    public var showAllModes: [String: Bool] = [:]
    /// Seconds before an unconfirmed mode change is undone (15 or 30).
    public var revertDelay = 15
    public var pendingRevert: PendingRevert?
    /// The keyboard's brightness keys change these displays (off: macOS handles them as before).
    public var brightnessKeys = true
    /// The Displays section in the menu bar menu.
    public var showInMenu = true

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case enabled, linkBrightness, keysTarget, showOverlay, blueLight, filters, showAllModes, revertDelay
        case pendingRevert, brightnessKeys, showInMenu
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DisplaySettings()
        enabled = container.lenient(Bool.self, forKey: .enabled) ?? true
        linkBrightness = container.lenient(Bool.self, forKey: .linkBrightness) ?? defaults.linkBrightness
        keysTarget = container.lenient(KeysTarget.self, forKey: .keysTarget) ?? defaults.keysTarget
        showOverlay = container.lenient(Bool.self, forKey: .showOverlay) ?? defaults.showOverlay
        blueLight = container.lenient(BlueLight.self, forKey: .blueLight) ?? defaults.blueLight
        filters = container.lenientDictionary([String: ModeFilter].self, forKey: .filters) ?? [:]
        showAllModes = container.lenientDictionary([String: Bool].self, forKey: .showAllModes) ?? [:]
        revertDelay = container.lenient(Int.self, forKey: .revertDelay) ?? defaults.revertDelay
        pendingRevert = container.lenient(PendingRevert.self, forKey: .pendingRevert)
        brightnessKeys = container.lenient(Bool.self, forKey: .brightnessKeys) ?? defaults.brightnessKeys
        showInMenu = container.lenient(Bool.self, forKey: .showInMenu) ?? defaults.showInMenu
    }
}
