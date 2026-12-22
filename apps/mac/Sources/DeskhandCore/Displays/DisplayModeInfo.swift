/// One display mode as the mode list shows it.
public struct DisplayModeInfo: Equatable, Sendable, Identifiable {
    /// The CGS mode number.
    public let id: Int32
    public let width: Int
    public let height: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// Rounded Hz.
    public let refresh: Int
    /// Bits per colour channel: 8 or 10.
    public let depth: Int
    public let usable: Bool
    /// The display has a notch, so its native-ratio modes use the area beside it.
    public let hasNotch: Bool

    public init(
        id: Int32, width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, refresh: Int, depth: Int,
        usable: Bool, hasNotch: Bool
    ) {
        self.id = id
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refresh = refresh
        self.depth = depth
        self.usable = usable
        self.hasNotch = hasNotch
    }

    public var hiDPI: Bool { pixelWidth > width }

    /// 16:9, 16:10, the taller ratio of a notched panel (≈ 1.54) that uses the area beside the notch, or
    /// any other ratio.
    public var aspect: ModeFilter.Aspect {
        guard height > 0 else { return .other }
        let ratio = Double(width) / Double(height)
        if abs(ratio - 16.0 / 9.0) < 0.018 { return .wide16x9 }
        if abs(ratio - 1.6) < 0.016 { return .wide16x10 }
        if hasNotch, (1.52...1.56).contains(ratio) { return .notch }
        return .other
    }
}
