// Adapted from LinearMouse (MIT), Copyright (c) 2021-2026 LinearMouse

public enum PointerMath {
    /// HID pointer resolution range accepted by the system; lower is faster.
    public static let resolutionRange: ClosedRange<Double> = 10...1995

    /// Maps LinearMouse's 0...1 pointer speed to `HIDPointerResolution`.
    public static func resolution(forSpeed speed: Double) -> Double {
        let resolution = 1 / (1.0 / 1200 + speed * (1.0 / 40 - 1.0 / 1200))
        return min(max(resolution, resolutionRange.lowerBound), resolutionRange.upperBound)
    }
}
