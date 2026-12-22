/// The gamma table of the blue light filter: blue is reduced most, green a little, red stays.
public enum BlueLightTable {
    public static func table(strength: Double, size: Int = 256) -> (red: [Float], green: [Float], blue: [Float]) {
        let strength = min(max(strength, 0), 1)
        let ramp = (0..<size).map { Double($0) / Double(max(size - 1, 1)) }
        let scaled = { (factor: Double) in ramp.map { Float($0 * factor) } }
        return (scaled(1), scaled(1 - 0.3 * strength), scaled(1 - 0.9 * strength))
    }
}
