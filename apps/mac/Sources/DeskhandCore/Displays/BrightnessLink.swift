/// Brightness arithmetic: key steps.
public enum BrightnessLink {
    /// One brightness key press: 1/16 like macOS, 1/64 with ⌥⇧; snaps to the step grid.
    public static func step(_ value: Double, up: Bool, fine: Bool) -> Double {
        let steps = fine ? 64.0 : 16.0
        let scaled = value * steps
        let next = up ? (scaled + 1e-6).rounded(.down) + 1 : (scaled - 1e-6).rounded(.up) - 1
        return clamp(next / steps)
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}
