import Foundation

/// A key with modifiers, stored as a Carbon key code and Carbon modifier bits
/// (what `RegisterEventHotKey` takes).
public struct KeyCombo: Codable, Hashable, Sendable {
    public static let command: UInt32 = 0x0100
    public static let shift: UInt32 = 0x0200
    public static let option: UInt32 = 0x0800
    public static let control: UInt32 = 0x1000

    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// As macOS menus show it: ⌃⌥⇧⌘ then the key.
    public var displayString: String {
        let symbols: [(UInt32, String)] = [
            (Self.control, "⌃"), (Self.option, "⌥"), (Self.shift, "⇧"), (Self.command, "⌘")
        ]
        return symbols.filter { modifiers & $0.0 != 0 }.map(\.1).joined() + Self.keyName(keyCode)
    }

    public static func keyName(_ code: UInt32) -> String {
        if let name = keyNames[code] { return name }
        return "Key \(code)"
    }

    private static let keyNames: [UInt32: String] = {
        let ansi: [(UInt32, String)] = [
            (0, "A"), (1, "S"), (2, "D"), (3, "F"), (4, "H"), (5, "G"), (6, "Z"), (7, "X"), (8, "C"), (9, "V"),
            (11, "B"), (12, "Q"), (13, "W"), (14, "E"), (15, "R"), (16, "Y"), (17, "T"), (18, "1"), (19, "2"),
            (20, "3"), (21, "4"), (22, "6"), (23, "5"), (24, "="), (25, "9"), (26, "7"), (27, "-"), (28, "8"),
            (29, "0"), (30, "]"), (31, "O"), (32, "U"), (33, "["), (34, "I"), (35, "P"), (37, "L"), (38, "J"),
            (39, "'"), (40, "K"), (41, ";"), (42, "\\"), (43, ","), (44, "/"), (45, "N"), (46, "M"), (47, "."),
            (50, "`")
        ]
        let special: [(UInt32, String)] = [
            (36, "↩"), (48, "⇥"), (49, "Space"), (51, "⌫"), (117, "⌦"),
            (123, "←"), (124, "→"), (125, "↓"), (126, "↑"),
            (122, "F1"), (120, "F2"), (99, "F3"), (118, "F4"), (96, "F5"), (97, "F6"), (98, "F7"), (100, "F8"),
            (101, "F9"), (109, "F10"), (103, "F11"), (111, "F12")
        ]
        return Dictionary(uniqueKeysWithValues: ansi + special)
    }()
}

/// Floating panel or attached to a screen edge.
public enum ShelfMode: String, Codable, Sendable, CaseIterable {
    case floating, edge
}

public enum ShelfEdge: String, Codable, Sendable, CaseIterable {
    case right, left, bottom
}

/// When the shelf shows itself while something is dragged in another app.
public enum DragAppearance: String, Codable, Sendable, CaseIterable {
    case dragStart, nearEdge, atPointer, never

    /// "Near the edge" only makes sense at an edge, "at the pointer" only for the floating panel.
    public static func options(for mode: ShelfMode) -> [DragAppearance] {
        switch mode {
        case .edge: [.dragStart, .nearEdge, .never]
        case .floating: [.dragStart, .atPointer, .never]
        }
    }

    public func valid(for mode: ShelfMode) -> DragAppearance {
        Self.options(for: mode).contains(self) ? self : .dragStart
    }
}

/// Where the floating shelf goes once it holds files; empty, it opens by the pointer.
public enum FloatingPosition: String, Codable, Sendable, CaseIterable {
    case topRight, topLeft, bottomRight, bottomLeft
    /// Where the user last dragged it (remembered per display arrangement).
    case lastPosition
}

/// What dragging a file out of the shelf does with it.
public enum DragOutBehaviour: String, Codable, Sendable, CaseIterable {
    /// The receiving app decides, as from Finder: move on the same disk, copy to another; ⌘ / ⌥ force.
    case likeFinder
    /// Always a copy; the original stays where it is.
    case alwaysCopy
}

/// How items show on the shelf.
public enum ShelfItemStyle: String, Codable, Sendable, CaseIterable {
    case tiles, list
}

public enum FloatingAnimation: String, Codable, Sendable, CaseIterable {
    case springPop, fadeRise, growFromPointer
}

/// An app whose drags never show the shelf (unless fn is held).
public struct IgnoredApp: Codable, Equatable, Hashable, Sendable {
    public var bundleID: String
    public var name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

public struct ShelfSettings: Codable, Equatable, Sendable {
    /// The Shelf module as a whole (off: no panel, shortcut, edge or drop targets; items stay).
    public var enabled = true
    /// Shows or hides the shelf from any app; nil until the user records one.
    public var showHideShortcut: KeyCombo?
    public var mode: ShelfMode
    public var edge: ShelfEdge
    public var appearWhileDragging: DragAppearance
    public var floatingAnimation: FloatingAnimation
    public var ignoredApps: [IgnoredApp]
    public var itemStyle: ShelfItemStyle = .tiles
    public var floatingPosition: FloatingPosition = .topRight
    // What the shelf does on its own, each one switchable; defaults keep the behaviour.
    /// Shows on the screen with the pointer and follows it; off: the screen with the menu bar.
    public var followPointerScreen = true
    /// A drag can end on the notch (MacBooks with one).
    public var notchDrop = true
    /// A drag can end on the menu bar icon.
    public var menuBarIconDrop = true
    /// An empty shelf goes once the pointer leaves it.
    public var hideEmptyOnPointerLeave = true
    /// Quick Look previews instead of file type icons.
    public var showPreviews = true
    /// Dragging the floating shelf to a screen edge docks it there (and pulling it off undocks it).
    public var dockByDragging = true
    /// The lock and remove buttons on the item under the pointer.
    public var hoverControls = true
    public var dragOut = DragOutBehaviour.likeFinder

    public init(
        showHideShortcut: KeyCombo? = nil, mode: ShelfMode = .floating, edge: ShelfEdge = .right,
        appearWhileDragging: DragAppearance = .dragStart, floatingAnimation: FloatingAnimation = .springPop,
        ignoredApps: [IgnoredApp] = []
    ) {
        self.showHideShortcut = showHideShortcut
        self.mode = mode
        self.edge = edge
        self.appearWhileDragging = appearWhileDragging
        self.floatingAnimation = floatingAnimation
        self.ignoredApps = ignoredApps
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, showHideShortcut, mode, edge, appearWhileDragging, floatingAnimation, ignoredApps, itemStyle,
             floatingPosition, followPointerScreen, notchDrop, menuBarIconDrop, hideEmptyOnPointerLeave, showPreviews,
             dockByDragging, hoverControls, dragOut
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ShelfSettings()
        enabled = container.lenient(Bool.self, forKey: .enabled) ?? true
        showHideShortcut = container.lenient(KeyCombo.self, forKey: .showHideShortcut)
        mode = container.lenient(ShelfMode.self, forKey: .mode) ?? defaults.mode
        edge = container.lenient(ShelfEdge.self, forKey: .edge) ?? defaults.edge
        appearWhileDragging = container.lenient(DragAppearance.self, forKey: .appearWhileDragging)
            ?? defaults.appearWhileDragging
        floatingAnimation = container.lenient(FloatingAnimation.self, forKey: .floatingAnimation)
            ?? defaults.floatingAnimation
        ignoredApps = container.lenientArray(IgnoredApp.self, forKey: .ignoredApps) ?? defaults.ignoredApps
        itemStyle = container.lenient(ShelfItemStyle.self, forKey: .itemStyle) ?? defaults.itemStyle
        floatingPosition = container.lenient(FloatingPosition.self, forKey: .floatingPosition)
            ?? defaults.floatingPosition
        func flag(_ key: CodingKeys, _ fallback: Bool) -> Bool {
            container.lenient(Bool.self, forKey: key) ?? fallback
        }
        followPointerScreen = flag(.followPointerScreen, defaults.followPointerScreen)
        notchDrop = flag(.notchDrop, defaults.notchDrop)
        menuBarIconDrop = flag(.menuBarIconDrop, defaults.menuBarIconDrop)
        hideEmptyOnPointerLeave = flag(.hideEmptyOnPointerLeave, defaults.hideEmptyOnPointerLeave)
        showPreviews = flag(.showPreviews, defaults.showPreviews)
        dockByDragging = flag(.dockByDragging, defaults.dockByDragging)
        hoverControls = flag(.hoverControls, defaults.hoverControls)
        dragOut = container.lenient(DragOutBehaviour.self, forKey: .dragOut) ?? defaults.dragOut
    }
}
