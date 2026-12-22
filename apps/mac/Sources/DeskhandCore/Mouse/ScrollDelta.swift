import Foundation

/// One scroll event's deltas; fields mirror the CGEvent scroll-wheel fields.
public struct ScrollDelta: Equatable, Sendable {
    public var lineY: Int64
    public var lineX: Int64
    public var pointY: Double
    public var pointX: Double
    public var fixedY: Double
    public var fixedX: Double
    public var isContinuous: Bool
    public var hasMomentum: Bool

    public init(
        lineY: Int64 = 0, lineX: Int64 = 0,
        pointY: Double = 0, pointX: Double = 0,
        fixedY: Double = 0, fixedX: Double = 0,
        isContinuous: Bool = false, hasMomentum: Bool = false
    ) {
        self.lineY = lineY
        self.lineX = lineX
        self.pointY = pointY
        self.pointX = pointX
        self.fixedY = fixedY
        self.fixedX = fixedX
        self.isContinuous = isContinuous
        self.hasMomentum = hasMomentum
    }
}
