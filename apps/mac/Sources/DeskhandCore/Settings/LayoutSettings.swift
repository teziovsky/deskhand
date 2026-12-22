import Foundation

/// Where in a display's visible area (no menu bar, no Dock) a window goes.
public enum Zone: Equatable, Hashable, Sendable {
    case full, left, right
    /// Only display and workspace; the window keeps its size.
    case keep
    /// Fractions 0…1 of the visible area, from its top-left corner.
    case frame(x: Double, y: Double, width: Double, height: Double)
}

extension Zone {
    /// A custom frame's fractions kept within 0…1 (a hand-edited file may hold anything).
    func normalized() -> Zone {
        guard case let .frame(x, y, width, height) = self else { return self }
        let clamp = { (value: Double) in min(max(value, 0), 1) }
        return .frame(x: clamp(x), y: clamp(y), width: clamp(width), height: clamp(height))
    }
}

extension Zone: Codable {
    private struct Fractions: Codable { var x, y, width, height: Double }
    private enum Keys: String, CodingKey { case frame }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let name = try? single.decode(String.self) {
            switch name {
            case "full": self = .full
            case "left": self = .left
            case "right": self = .right
            default: self = .keep
            }
            return
        }
        let container = try decoder.container(keyedBy: Keys.self)
        let fractions = try container.decode(Fractions.self, forKey: .frame)
        self = .frame(x: fractions.x, y: fractions.y, width: fractions.width, height: fractions.height)
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .full, .left, .right, .keep:
            var single = encoder.singleValueContainer()
            try single.encode(String(describing: self))
        case let .frame(x, y, width, height):
            var container = encoder.container(keyedBy: Keys.self)
            try container.encode(Fractions(x: x, y: y, width: width, height: height), forKey: .frame)
        }
    }
}

/// A display in a layout variant.
public struct LayoutDisplay: Codable, Hashable, Sendable {
    public var key: DisplayKey
    /// Which of several identical monitors (same key) this is, from the left.
    public var index: Int
    public var name: String
    public var isBuiltIn: Bool
    /// Points; for drawing the map.
    public var width: Double
    public var height: Double

    public init(key: DisplayKey, index: Int = 0, name: String, isBuiltIn: Bool, width: Double, height: Double) {
        self.key = key
        self.index = index
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.width = width
        self.height = height
    }

    /// Same physical monitor (key and index), whatever its size or name now.
    public func isSame(as other: LayoutDisplay) -> Bool { key == other.key && index == other.index }
}

/// Where one app goes.
public struct Placement: Codable, Hashable, Sendable {
    public var bundleID: String
    public var appName: String
    /// Index into the variant's `displays`.
    public var display: Int
    /// AeroSpace workspace; nil leaves it.
    public var workspace: String?
    public var zone: Zone
    /// Open the app when it is not running.
    public var launch: Bool

    public init(
        bundleID: String, appName: String, display: Int, workspace: String? = nil, zone: Zone, launch: Bool = false
    ) {
        self.bundleID = bundleID
        self.appName = appName
        self.display = display
        self.workspace = workspace
        self.zone = zone
        self.launch = launch
    }

    private enum CodingKeys: String, CodingKey { case bundleID, appName, display, workspace, zone, launch }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try container.decode(String.self, forKey: .bundleID)
        appName = container.lenient(String.self, forKey: .appName) ?? bundleID
        display = container.lenient(Int.self, forKey: .display) ?? 0
        workspace = container.lenient(String.self, forKey: .workspace)
        zone = container.lenient(Zone.self, forKey: .zone) ?? .keep
        launch = container.lenient(Bool.self, forKey: .launch) ?? false
    }
}

/// A layout for one set of displays.
public struct LayoutVariant: Codable, Hashable, Sendable {
    /// Left to right.
    public var displays: [LayoutDisplay]
    public var placements: [Placement]

    public init(displays: [LayoutDisplay], placements: [Placement] = []) {
        self.displays = displays
        self.placements = placements
    }

    private enum CodingKeys: String, CodingKey { case displays, placements }

    /// The displays are all or nothing (placements point at them by position); a placement that does not
    /// decode is left out.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        displays = try container.decode([LayoutDisplay].self, forKey: .displays)
        placements = container.lenientArray(Placement.self, forKey: .placements) ?? []
    }

    /// The same monitors, in any order.
    public func hasSameDisplays(as other: [LayoutDisplay]) -> Bool {
        displays.isSameSet(as: other)
    }

    /// This variant's apps for another set of displays: an app stays on its display where the set has it,
    /// and goes to the first display where it does not.
    public func copied(to target: [LayoutDisplay]) -> LayoutVariant {
        var copy = LayoutVariant(displays: target)
        copy.placements = placements.map { placement in
            var moved = placement
            let source = displays.indices.contains(placement.display) ? displays[placement.display] : nil
            moved.display = source.flatMap { source in target.firstIndex { $0.isSame(as: source) } } ?? 0
            return moved
        }
        return copy
    }
}

extension Array where Element == LayoutDisplay {
    /// The same monitors, in any order.
    public func isSameSet(as other: [LayoutDisplay]) -> Bool {
        count == other.count && allSatisfy { mine in other.contains { $0.isSame(as: mine) } }
    }
}

/// A named arrangement of app windows, one variant per set of displays, under one shortcut.
public struct WindowLayout: Codable, Equatable, Identifiable, Sendable {
    /// What happens to windows of apps the variant does not list.
    public enum OthersPolicy: String, Codable, Sendable, CaseIterable { case leave, minimize, hide }
    /// When no variant has exactly the connected displays.
    public enum Fallback: String, Codable, Sendable, CaseIterable { case closest, none }

    public var id: UUID
    public var name: String
    public var combo: KeyCombo?
    public var variants: [LayoutVariant]
    public var others: OthersPolicy
    public var fallback: Fallback

    public init(
        id: UUID = UUID(), name: String, combo: KeyCombo? = nil, variants: [LayoutVariant] = [],
        others: OthersPolicy = .leave, fallback: Fallback = .closest
    ) {
        self.id = id
        self.name = name
        self.combo = combo
        self.variants = variants
        self.others = others
        self.fallback = fallback
    }

    /// The variant for exactly these displays; nil while this layout is not set up for them.
    public func variant(for displays: [LayoutDisplay]) -> LayoutVariant? {
        variants.first { $0.hasSameDisplays(as: displays) }
    }

    private enum CodingKeys: String, CodingKey { case id, name, combo, variants, others, fallback }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.lenient(UUID.self, forKey: .id) ?? UUID()
        name = container.lenient(String.self, forKey: .name) ?? ""
        combo = container.lenient(KeyCombo.self, forKey: .combo)
        variants = container.lenientArray(LayoutVariant.self, forKey: .variants) ?? []
        others = container.lenient(OthersPolicy.self, forKey: .others) ?? .leave
        fallback = container.lenient(Fallback.self, forKey: .fallback) ?? .closest
    }
}

/// The workspaces seen on each display of one set of displays. AeroSpace only reports workspaces that exist
/// at the moment, and the names can differ with the set (L1…R3 with two monitors, 1…4 with one), so the
/// names are remembered per set as they are seen or typed.
public struct KnownWorkspaces: Codable, Equatable, Sendable {
    public var displays: [LayoutDisplay]
    /// `names[i]` belongs to `displays[i]`.
    public var names: [[String]]

    public init(displays: [LayoutDisplay], names: [[String]]) {
        self.displays = displays
        self.names = names
    }
}

/// The Layouts module.
public struct LayoutSettings: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var layouts: [WindowLayout]
    /// The sets of displays the user works with, shared by every layout: each layout has a place for one
    /// variant per set (and no variant while it is not set up for it).
    public var displaySets: [[LayoutDisplay]]
    /// Workspace names per display, for each set on the list.
    public var knownWorkspaces: [KnownWorkspaces] = []
    /// What the window manager setup says the workspaces are called, per number of displays and position
    /// from the left. Where there is one, it is the truth for sets of that size.
    public var workspaceSchemes: [WorkspaceScheme] = []

    public init(enabled: Bool = true, layouts: [WindowLayout] = [], displaySets: [[LayoutDisplay]] = []) {
        self.enabled = enabled
        self.layouts = layouts
        self.displaySets = displaySets
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, layouts, displaySets, knownWorkspaces, workspaceSchemes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = container.lenient(Bool.self, forKey: .enabled) ?? true
        layouts = container.lenientArray(WindowLayout.self, forKey: .layouts) ?? []
        // A file from before the shared list has none: `normalized` collects the sets from the variants.
        displaySets = container.lenientArray([LayoutDisplay].self, forKey: .displaySets) ?? []
        knownWorkspaces = container.lenientArray(KnownWorkspaces.self, forKey: .knownWorkspaces) ?? []
        workspaceSchemes = container.lenientArray(WorkspaceScheme.self, forKey: .workspaceSchemes) ?? []
    }

    // MARK: Workspace names by position

    /// The scheme's names for the display at `position` (0 = leftmost) of a set of `count` displays; empty
    /// when no scheme was given for sets of that size.
    public func schemeWorkspaces(at position: Int, of count: Int) -> [String] {
        guard let scheme = workspaceSchemes.first(where: { $0.displayCount == count }),
              scheme.names.indices.contains(position) else { return [] }
        return scheme.names[position]
    }

    /// Takes a scheme. A new or changed one also drops the names remembered for sets of that size: they were
    /// collected under the previous names. False when it is the scheme already stored.
    @discardableResult
    public mutating func setScheme(_ scheme: WorkspaceScheme) -> Bool {
        guard workspaceSchemes.first(where: { $0.displayCount == scheme.displayCount }) != scheme else {
            return false
        }
        workspaceSchemes.removeAll { $0.displayCount == scheme.displayCount }
        workspaceSchemes.append(scheme)
        knownWorkspaces.removeAll { $0.displays.count == scheme.displayCount }
        return true
    }

    /// Makes the apps of one set follow its scheme: `order` is the set's displays from the left. An app on a
    /// workspace its display does not have there (the set had other names, or the monitors swapped sides)
    /// goes to the display's workspace with the same number: "1" or "S1" in the middle becomes "C1".
    public mutating func conformWorkspaces(of order: [LayoutDisplay]) {
        for layout in layouts.indices {
            for variant in layouts[layout].variants.indices
            where layouts[layout].variants[variant].hasSameDisplays(as: order) {
                let displays = layouts[layout].variants[variant].displays
                for index in layouts[layout].variants[variant].placements.indices {
                    let placement = layouts[layout].variants[variant].placements[index]
                    guard let workspace = placement.workspace, displays.indices.contains(placement.display),
                          let position = order.firstIndex(where: { $0.isSame(as: displays[placement.display]) })
                    else { continue }
                    let valid = schemeWorkspaces(at: position, of: order.count)
                    guard !valid.isEmpty, !valid.contains(workspace),
                          let number = Self.trailingNumber(workspace),
                          let match = valid.first(where: { Self.trailingNumber($0) == number }) else { continue }
                    layouts[layout].variants[variant].placements[index].workspace = match
                }
            }
        }
        forgetReplacedWorkspaces(of: order)
    }

    /// Remembered names the scheme replaces with its own of the same number (C2 on the right display, kept
    /// from a copy, is R2 there) are forgotten, so they do not show as workspaces of their own. Names
    /// without a counterpart (L4 typed with "+") stay.
    private mutating func forgetReplacedWorkspaces(of order: [LayoutDisplay]) {
        guard let entry = knownWorkspaces.firstIndex(where: { $0.displays.isSameSet(as: order) }) else { return }
        let known = knownWorkspaces[entry]
        for index in known.displays.indices where known.names.indices.contains(index) {
            guard let position = order.firstIndex(where: { $0.isSame(as: known.displays[index]) }) else { continue }
            let valid = schemeWorkspaces(at: position, of: order.count)
            guard !valid.isEmpty else { continue }
            let numbers = Set(valid.compactMap(Self.trailingNumber))
            knownWorkspaces[entry].names[index].removeAll { name in
                !valid.contains(name) && Self.trailingNumber(name).map(numbers.contains) == true
            }
        }
    }

    static func trailingNumber(_ name: String) -> Int? {
        let digits = String(name.reversed().prefix(while: \.isNumber).reversed())
        return Int(digits)
    }

    // MARK: Workspaces per set

    /// The workspaces remembered for a display of a set, in their natural order (L1, L2, L10).
    public func workspaces(on display: LayoutDisplay, in set: [LayoutDisplay]) -> [String] {
        guard let known = knownWorkspaces.first(where: { $0.displays.isSameSet(as: set) }),
              let index = known.displays.firstIndex(where: { $0.isSame(as: display) }),
              known.names.indices.contains(index) else { return [] }
        return known.names[index]
    }

    /// Adds names seen on the set's displays (`names[i]` for `set[i]`); false when all were known already.
    @discardableResult
    public mutating func learnWorkspaces(_ names: [[String]], for set: [LayoutDisplay]) -> Bool {
        guard !set.isEmpty else { return false }
        var known = knownWorkspaces.first { $0.displays.isSameSet(as: set) }
            ?? KnownWorkspaces(displays: set, names: Array(repeating: [], count: set.count))
        let before = known
        for (display, seen) in zip(set, names) {
            guard let index = known.displays.firstIndex(where: { $0.isSame(as: display) }) else { continue }
            while known.names.count <= index { known.names.append([]) }
            let all = Set(known.names[index]).union(seen.filter { !$0.isEmpty })
            known.names[index] = all.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        guard known != before || !knownWorkspaces.contains(where: { $0.displays.isSameSet(as: set) }) else {
            return false
        }
        guard known.names.contains(where: { !$0.isEmpty }) else { return false }
        knownWorkspaces.removeAll { $0.displays.isSameSet(as: set) }
        knownWorkspaces.append(known)
        return true
    }

    /// Replaces the names of a set (`names[i]` for `set[i]`) with a list that is known to be complete.
    public mutating func setWorkspaces(_ names: [[String]], for set: [LayoutDisplay]) {
        guard !set.isEmpty else { return }
        knownWorkspaces.removeAll { $0.displays.isSameSet(as: set) }
        learnWorkspaces(names, for: set)
    }

    public mutating func forgetWorkspace(_ name: String, on display: LayoutDisplay, in set: [LayoutDisplay]) {
        guard let entry = knownWorkspaces.firstIndex(where: { $0.displays.isSameSet(as: set) }),
              let index = knownWorkspaces[entry].displays.firstIndex(where: { $0.isSame(as: display) }),
              knownWorkspaces[entry].names.indices.contains(index) else { return }
        knownWorkspaces[entry].names[index].removeAll { $0 == name }
    }

    /// A workspace of one display of a set gets another name (renamed in AeroSpace): in the
    /// remembered names and for every app a layout places on it there. An existing name takes them in.
    public mutating func renameWorkspace(
        _ old: String, to new: String, on display: LayoutDisplay, in set: [LayoutDisplay]
    ) {
        guard !new.isEmpty, new != old else { return }
        for layout in layouts.indices {
            for variant in layouts[layout].variants.indices
            where layouts[layout].variants[variant].hasSameDisplays(as: set) {
                let displays = layouts[layout].variants[variant].displays
                for placement in layouts[layout].variants[variant].placements.indices {
                    let current = layouts[layout].variants[variant].placements[placement]
                    guard current.workspace == old, displays.indices.contains(current.display),
                          displays[current.display].isSame(as: display) else { continue }
                    layouts[layout].variants[variant].placements[placement].workspace = new
                }
            }
        }
        forgetWorkspace(old, on: display, in: set)
        learnWorkspaces(set.map { $0.isSame(as: display) ? [new] : [] }, for: set)
    }

    /// A variant's apps for another set (`LayoutVariant.copied(to:)`), with workspaces that set knows: a
    /// workspace the target display does not have becomes the one at the same position there (the first of
    /// one display to the first of the other), so "1" of a single display does not end up on a pair of
    /// monitors that only has L1…R3. With a scheme for sets of the target's size the names stay as they are:
    /// `conformWorkspaces` then gives each the scheme's name with the same number (C2 → R2), which the
    /// position among the names the target happens to know would not (it made C2 → R1).
    public func copied(_ variant: LayoutVariant, to target: [LayoutDisplay]) -> LayoutVariant {
        var copy = variant.copied(to: target)
        if workspaceSchemes.contains(where: { $0.displayCount == target.count }) { return copy }
        for index in copy.placements.indices {
            let placement = copy.placements[index]
            guard let workspace = placement.workspace, target.indices.contains(placement.display) else { continue }
            let there = workspaces(on: target[placement.display], in: target)
            guard !there.isEmpty, !there.contains(workspace) else { continue }
            let sourceDisplay = variant.placements[index].display
            let here = variant.displays.indices.contains(sourceDisplay)
                ? workspaces(on: variant.displays[sourceDisplay], in: variant.displays) : []
            let position = here.firstIndex(of: workspace) ?? 0
            copy.placements[index].workspace = there[min(position, there.count - 1)]
        }
        return copy
    }

    /// How many layouts are set up for this set.
    public func layoutCount(for displays: [LayoutDisplay]) -> Int {
        layouts.count { $0.variant(for: displays) != nil }
    }

    /// Takes the set off the list, with its variant in every layout.
    public mutating func removeSet(_ displays: [LayoutDisplay]) {
        displaySets.removeAll { $0.isSameSet(as: displays) }
        knownWorkspaces.removeAll { $0.displays.isSameSet(as: displays) }
        for index in layouts.indices {
            layouts[index].variants.removeAll { $0.hasSameDisplays(as: displays) }
        }
    }

    /// The rules the rest relies on: a variant always places something (an empty one would arrange nothing
    /// instead of leaving the choice to the layout's fallback), each set is listed once, and every set a
    /// variant is for is on the list (which is also how a file from before the list gets it).
    func normalized() -> LayoutSettings {
        var copy = self
        var sets: [[LayoutDisplay]] = []
        func add(_ displays: [LayoutDisplay]) {
            if !displays.isEmpty, !sets.contains(where: { $0.isSameSet(as: displays) }) { sets.append(displays) }
        }
        displaySets.forEach(add)
        for index in copy.layouts.indices {
            copy.layouts[index].variants.removeAll(where: \.placements.isEmpty)
            for variant in copy.layouts[index].variants.indices {
                let placements = copy.layouts[index].variants[variant].placements
                copy.layouts[index].variants[variant].placements = placements.map { placement in
                    var placement = placement
                    placement.zone = placement.zone.normalized()
                    return placement
                }
                add(copy.layouts[index].variants[variant].displays)
            }
        }
        copy.displaySets = sets
        // Names are kept for the sets on the list, and every workspace an app is placed on is known there.
        copy.knownWorkspaces = knownWorkspaces.filter { known in sets.contains { $0.isSameSet(as: known.displays) } }
        for layout in copy.layouts {
            for variant in layout.variants {
                let used = variant.displays.indices.map { display in
                    variant.placements.filter { $0.display == display }.compactMap(\.workspace)
                }
                copy.learnWorkspaces(used, for: variant.displays)
            }
        }
        return copy
    }
}
