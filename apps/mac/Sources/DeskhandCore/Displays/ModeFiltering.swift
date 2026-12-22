/// The mode list's filters and the notch switch.
public enum ModeFiltering {
    /// Modes matching the filter (or all of them), each mode once: HiDPI first, then larger, then faster.
    public static func filtered(_ modes: [DisplayModeInfo], by filter: ModeFilter, showAll: Bool) -> [DisplayModeInfo] {
        let matching = showAll ? modes : modes.filter { matches($0, filter) }
        var seen = Set<String>()
        let unique = matching.filter { mode in
            seen.insert("\(mode.width)x\(mode.height)@\(mode.refresh)/\(mode.depth)/\(mode.hiDPI)").inserted
        }
        return unique.sorted { lhs, rhs in
            if lhs.hiDPI != rhs.hiDPI { return lhs.hiDPI }
            if lhs.width != rhs.width { return lhs.width > rhs.width }
            if lhs.height != rhs.height { return lhs.height > rhs.height }
            return lhs.refresh > rhs.refresh
        }
    }

    /// The same mode on the other side of the notch switch: a notch mode ↔ its 16:10 mode (same width,
    /// refresh and scale).
    public static func notchPartner(of mode: DisplayModeInfo, in modes: [DisplayModeInfo]) -> DisplayModeInfo? {
        let target: ModeFilter.Aspect
        switch mode.aspect {
        case .notch: target = .wide16x10
        case .wide16x10 where mode.hasNotch: target = .notch
        default: return nil
        }
        return modes.first {
            $0.aspect == target && $0.width == mode.width && $0.refresh == mode.refresh && $0.hiDPI == mode.hiDPI
                && $0.depth == mode.depth
        }
    }

    private static func matches(_ mode: DisplayModeInfo, _ filter: ModeFilter) -> Bool {
        guard filter.aspects.contains(mode.aspect) else { return false }
        guard filter.refreshRates.contains(mode.refresh), filter.depths.contains(mode.depth) else { return false }
        return mode.hiDPI ? filter.hiDPI : filter.loDPI
    }
}
