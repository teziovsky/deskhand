import CoreGraphics
import DeskhandCore

/// Maps CGEvent scroll-wheel fields to `ScrollDelta` and back.
nonisolated enum ScrollEventAdapter {
    /// Written to `.eventSourceUserData` on events the app posts, so the tap leaves them alone.
    static let syntheticMarker: Int64 = 0x54_5A_4D_42

    static func read(_ event: CGEvent) -> ScrollDelta {
        ScrollDelta(
            lineY: event.getIntegerValueField(.scrollWheelEventDeltaAxis1),
            lineX: event.getIntegerValueField(.scrollWheelEventDeltaAxis2),
            pointY: event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1),
            pointX: event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2),
            fixedY: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1),
            fixedX: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2),
            isContinuous: event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0,
            hasMomentum: event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0)
    }

    /// Writes the deltas only; continuity and momentum describe the hardware event and are left as is.
    /// Order matters: setting a line delta makes CoreGraphics recompute the fixed and point deltas.
    static func write(_ delta: ScrollDelta, to event: CGEvent) {
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: delta.lineY)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: delta.lineX)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: delta.fixedY)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: delta.fixedX)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: delta.pointY)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: delta.pointX)
    }
}
