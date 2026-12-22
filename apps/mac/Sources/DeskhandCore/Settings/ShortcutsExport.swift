import Foundation

/// Every shortcut and swipe the app owns, for tools outside it (e.g. a shortcut map,
/// `~/.config/shortcuts/generate.py`). Written next to the default settings file, where scripts can read it
/// even when the settings themselves live in iCloud Drive.
public struct ShortcutsExport: Codable, Equatable, Sendable {
    /// A combination as stored (Carbon key code and modifier bits) and as macOS menus show it.
    public struct Combo: Codable, Equatable, Sendable {
        public var keyCode: UInt32
        public var modifiers: UInt32
        public var display: String

        public init(keyCode: UInt32, modifiers: UInt32, display: String) {
            self.keyCode = keyCode
            self.modifiers = modifiers
            self.display = display
        }

        init?(_ combo: KeyCombo?) {
            guard let combo else { return nil }
            self.init(keyCode: combo.keyCode, modifiers: combo.modifiers, display: combo.displayString)
        }
    }

    public struct Modules: Codable, Equatable, Sendable {
        public var mouse, shelf, displays, switcher, layouts: Bool
    }

    public struct Switcher: Codable, Equatable, Sendable {
        public var name: String
        public var combo: Combo?
        /// Opens this list while one of `exceptionApps` is in front (they keep `combo` for themselves).
        public var exceptionCombo: Combo?
        public var exceptionApps: [String]
        public var desktops: String
        public var apps: String
    }

    public struct Layout: Codable, Equatable, Sendable {
        public var name: String
        public var combo: Combo?
    }

    /// A trackpad swipe with an action; `kind` is shell, shortcut or switcher (macOS swipes are left out).
    public struct Gesture: Codable, Equatable, Sendable {
        public var profile: String
        public var gesture: String
        public var kind: String
        public var command: String?
        public var combo: Combo?
        /// The switcher shortcut's name.
        public var switcher: String?
    }

    public var version = 1
    public var modules: Modules
    public var switcher: [Switcher]
    public var shelfShowHide: Combo?
    public var layouts: [Layout]
    /// The keyboard's brightness keys change the displays (F1 / F2).
    public var brightnessKeys: Bool
    public var gestures: [Gesture]

    public init(settings: AppSettings) {
        modules = Modules(
            mouse: settings.mouse.enabled, shelf: settings.shelf.enabled, displays: settings.displays.enabled,
            switcher: settings.switcher.enabled, layouts: settings.layouts.enabled)
        switcher = settings.switcher.shortcuts.map {
            Switcher(
                name: $0.name, combo: Combo($0.combo), exceptionCombo: Combo($0.exceptionCombo),
                exceptionApps: $0.exceptionApps.map(\.name), desktops: $0.desktops.rawValue, apps: $0.apps.rawValue)
        }
        shelfShowHide = Combo(settings.shelf.showHideShortcut)
        layouts = settings.layouts.layouts.map { Layout(name: $0.name, combo: Combo($0.combo)) }
        brightnessKeys = settings.displays.brightnessKeys
        let switcherNames = Dictionary(
            settings.switcher.shortcuts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        gestures = settings.mouse.profiles.flatMap { profile in
            SwipeGesture.all.compactMap { swipe -> Gesture? in
                var gesture = Gesture(profile: profile.name, gesture: swipe.key, kind: "")
                switch profile.gestures[swipe] {
                case nil, .system:
                    return nil
                case .shell(let command):
                    gesture.kind = "shell"
                    gesture.command = command
                case .shortcut(let combo):
                    gesture.kind = "shortcut"
                    gesture.combo = Combo(combo)
                case .switcher(let id):
                    gesture.kind = "switcher"
                    gesture.switcher = switcherNames[id] ?? id.uuidString
                }
                return gesture
            }
        }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// Writes the export for `settings`, leaving the file alone when nothing in it changed
    /// (a file watcher on it then only fires for real changes).
    public static func write(_ settings: AppSettings, to url: URL) throws {
        let data = try ShortcutsExport(settings: settings).encoded()
        if (try? Data(contentsOf: url)) == data { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

extension ShortcutsExport.Gesture {
    init(profile: String, gesture: String, kind: String) {
        self.init(profile: profile, gesture: gesture, kind: kind, command: nil, combo: nil, switcher: nil)
    }
}
