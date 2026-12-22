import Foundation

/// The variant to use for the connected displays.
public struct LayoutMatch: Equatable, Sendable {
    public var variant: LayoutVariant
    /// Variant display index → current display index.
    public var displayMap: [Int: Int]
    /// The variant has exactly these monitors (not the closest one).
    public var exact: Bool

    public init(variant: LayoutVariant, displayMap: [Int: Int], exact: Bool) {
        self.variant = variant
        self.displayMap = displayMap
        self.exact = exact
    }
}

public enum LayoutMatcher {
    /// `current` is left to right.
    public static func match(current: [LayoutDisplay], layout: WindowLayout) -> LayoutMatch? {
        for variant in layout.variants where variant.hasSameDisplays(as: current) {
            var map: [Int: Int] = [:]
            for (index, display) in variant.displays.enumerated() {
                map[index] = current.firstIndex { $0.isSame(as: display) }
            }
            return LayoutMatch(variant: variant, displayMap: map, exact: true)
        }
        guard layout.fallback == .closest else { return nil }
        let hasBuiltIn = current.contains(where: \.isBuiltIn)
        guard let variant = layout.variants.first(where: {
            $0.displays.count == current.count && $0.displays.contains(where: \.isBuiltIn) == hasBuiltIn
        }) else { return nil }
        return LayoutMatch(variant: variant, displayMap: pairFromLeft(variant.displays, current), exact: false)
    }

    /// Built-in to built-in, then the external ones left to right.
    private static func pairFromLeft(_ saved: [LayoutDisplay], _ current: [LayoutDisplay]) -> [Int: Int] {
        var map: [Int: Int] = [:]
        if let savedBuiltIn = saved.firstIndex(where: \.isBuiltIn),
           let currentBuiltIn = current.firstIndex(where: \.isBuiltIn) {
            map[savedBuiltIn] = currentBuiltIn
        }
        let savedExternal = saved.indices.filter { !saved[$0].isBuiltIn }
        let currentExternal = current.indices.filter { !current[$0].isBuiltIn }
        for (from, to) in zip(savedExternal, currentExternal) { map[from] = to }
        return map
    }
}
