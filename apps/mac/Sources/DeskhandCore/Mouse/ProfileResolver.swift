import Foundation

public struct ResolvedMouseSettings: Equatable, Sendable {
    public var pointer: PointerSettings
    public var scroll: ScrollSettings
    /// Trackpad swipes with an action; a missing gesture is macOS's.
    public var gestures: [SwipeGesture: GestureAction]
    public var swipeDistance: Double

    public init(
        pointer: PointerSettings = PointerSettings(), scroll: ScrollSettings = ScrollSettings(),
        gestures: [SwipeGesture: GestureAction] = [:], swipeDistance: Double = MouseProfile.defaultSwipeDistance
    ) {
        self.pointer = pointer
        self.scroll = scroll
        self.gestures = gestures
        self.swipeDistance = swipeDistance
    }
}

public enum ProfileResolver {
    /// Merges every matching profile in list order; later non-nil fields win.
    public static func resolve(for device: DeviceIdentity, profiles: [MouseProfile]) -> ResolvedMouseSettings {
        profiles
            .filter { matches($0.match, device) }
            .reduce(into: ResolvedMouseSettings()) { result, profile in merge(profile, into: &result) }
    }

    /// What a profile inherits: the merge of the profiles listed before it that match every device
    /// it matches (same category; each ID they constrain equal to this profile's). `sources` are those
    /// profiles in list order, so the last one setting a field is where that field comes from.
    public static func inherited(before profileID: UUID, in profiles: [MouseProfile])
        -> (settings: ResolvedMouseSettings, sources: [MouseProfile]) {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }) else {
            return (ResolvedMouseSettings(), [])
        }
        let match = profiles[index].match
        let sources = profiles[..<index].filter { covers($0.match, match) }
        let settings = sources.reduce(into: ResolvedMouseSettings()) { merge($1, into: &$0) }
        return (settings, Array(sources))
    }

    private static func covers(_ outer: DeviceMatch, _ inner: DeviceMatch) -> Bool {
        outer.category == inner.category
            && (outer.vendorID == nil || outer.vendorID == inner.vendorID)
            && (outer.productID == nil || outer.productID == inner.productID)
            && (outer.serialNumber == nil || outer.serialNumber == inner.serialNumber)
    }

    public static func matches(_ match: DeviceMatch, _ device: DeviceIdentity) -> Bool {
        match.category == device.category
            && match.vendorID.map { $0 == device.vendorID } ?? true
            && match.productID.map { $0 == device.productID } ?? true
            && match.serialNumber.map { $0 == device.serialNumber } ?? true
    }

    private static func merge(_ profile: MouseProfile, into result: inout ResolvedMouseSettings) {
        merge(profile.pointer, into: &result.pointer)
        merge(profile.scroll, into: &result.scroll)
        // Per gesture: a later profile's entry (even "system") replaces an earlier one.
        result.gestures.merge(profile.gestures) { _, later in later }
        result.swipeDistance = profile.swipeDistance ?? result.swipeDistance
    }

    private static func merge(_ over: PointerSettings, into base: inout PointerSettings) {
        base.disableAcceleration = over.disableAcceleration ?? base.disableAcceleration
        base.speed = over.speed ?? base.speed
    }

    private static func merge(_ over: ScrollSettings, into base: inout ScrollSettings) {
        base.reverseVertical = over.reverseVertical ?? base.reverseVertical
        base.reverseHorizontal = over.reverseHorizontal ?? base.reverseHorizontal
        base.acceleration = merged(base.acceleration, over.acceleration)
        base.speed = merged(base.speed, over.speed)
        base.modifiers.merge(over.modifiers) { _, new in new }
    }

    private static func merged(_ base: Axes<Double>, _ over: Axes<Double>) -> Axes<Double> {
        Axes(vertical: over.vertical ?? base.vertical, horizontal: over.horizontal ?? base.horizontal)
    }
}
