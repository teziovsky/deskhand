import Foundation

/// One way to open the window switcher: a shortcut and which windows it lists, in what order and how.
public struct SwitcherShortcut: Codable, Equatable, Identifiable, Sendable {
    public enum DesktopScope: String, Codable, Sendable { case visible, all }
    public enum ScreenScope: String, Codable, Sendable { case all, pointer, activeWindow }
    public enum AppScope: String, Codable, Sendable { case all, activeApp }
    /// Where minimized windows and windows of hidden apps go.
    public enum Placement: String, Codable, Sendable { case atEnd, inOrder, hide }
    public enum View: String, Codable, Sendable { case list, thumbnails }
    public enum Order: String, Codable, Sendable { case recent, byApp, byDesktop }

    public var id: UUID
    public var name: String
    /// Nil until recorded (a new shortcut).
    public var combo: KeyCombo?
    public var desktops: DesktopScope = .visible
    public var screens: ScreenScope = .all
    public var apps: AppScope = .all
    public var minimized: Placement = .atEnd
    public var hiddenApps: Placement = .atEnd
    public var view: View = .list
    public var order: Order = .recent
    public var showDesktopNumber = false
    /// Native macOS tabs (e.g. Ghostty) show as one window with a tab count.
    public var foldTabs = true
    /// Apps that keep `combo` for themselves: while one is in front, the shortcut goes to it and the switcher
    /// opens with `exceptionCombo` instead (e.g. ⌘` stays the app's, ⌘⌥` opens the switcher).
    public var exceptionApps: [ExceptionApp] = []
    /// Nil: nothing opens this list while an exception app is in front.
    public var exceptionCombo: KeyCombo?

    public init(id: UUID = UUID(), name: String, combo: KeyCombo? = nil) {
        self.id = id
        self.name = name
        self.combo = combo
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, combo, desktops, screens, apps, minimized, hiddenApps, view, order, showDesktopNumber, foldTabs
        case exceptionApps, exceptionCombo
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = SwitcherShortcut(name: "")
        id = container.lenient(UUID.self, forKey: .id) ?? UUID()
        name = container.lenient(String.self, forKey: .name) ?? ""
        combo = container.lenient(KeyCombo.self, forKey: .combo)
        desktops = container.lenient(DesktopScope.self, forKey: .desktops) ?? defaults.desktops
        screens = container.lenient(ScreenScope.self, forKey: .screens) ?? defaults.screens
        apps = container.lenient(AppScope.self, forKey: .apps) ?? defaults.apps
        minimized = container.lenient(Placement.self, forKey: .minimized) ?? defaults.minimized
        hiddenApps = container.lenient(Placement.self, forKey: .hiddenApps) ?? defaults.hiddenApps
        view = container.lenient(View.self, forKey: .view) ?? defaults.view
        order = container.lenient(Order.self, forKey: .order) ?? defaults.order
        showDesktopNumber = container.lenient(Bool.self, forKey: .showDesktopNumber)
            ?? defaults.showDesktopNumber
        foldTabs = container.lenient(Bool.self, forKey: .foldTabs) ?? defaults.foldTabs
        exceptionApps = container.lenientArray(ExceptionApp.self, forKey: .exceptionApps) ?? []
        exceptionCombo = container.lenient(KeyCombo.self, forKey: .exceptionCombo)
    }

    /// The combination that opens this list while `frontmost` (a bundle id) is in front.
    public func effectiveCombo(frontmost: String?) -> KeyCombo? {
        guard let frontmost, exceptionApps.contains(where: { $0.bundleID == frontmost }) else { return combo }
        return exceptionCombo
    }

    /// The suggested combination for exception apps: the same one with ⌥ (⌘` → ⌘⌥`).
    public var suggestedExceptionCombo: KeyCombo? {
        guard let combo, combo.modifiers & KeyCombo.option == 0 else { return nil }
        return KeyCombo(keyCode: combo.keyCode, modifiers: combo.modifiers | KeyCombo.option)
    }

    /// ⌘⇥ visible desktops, ⌘⌥⇥ all desktops, ⌘` the active app.
    /// Fixed ids so a swipe that opens one keeps working after a reset.
    public static let defaults: [SwitcherShortcut] = {
        var visible = SwitcherShortcut(
            id: UUID(uuidString: "5B1A0003-0000-4000-8000-000000000001")!, name: "Visible desktops",
            combo: KeyCombo(keyCode: 48, modifiers: KeyCombo.command))
        visible.desktops = .visible
        var all = SwitcherShortcut(
            id: UUID(uuidString: "5B1A0003-0000-4000-8000-000000000002")!, name: "All desktops",
            combo: KeyCombo(keyCode: 48, modifiers: KeyCombo.command | KeyCombo.option))
        all.desktops = .all
        all.view = .thumbnails
        all.showDesktopNumber = true
        var app = SwitcherShortcut(
            id: UUID(uuidString: "5B1A0003-0000-4000-8000-000000000003")!, name: "Active app",
            combo: KeyCombo(keyCode: 50, modifiers: KeyCombo.command))
        app.apps = .activeApp
        return [visible, all, app]
    }()
}

/// An app whose own shortcut a switcher shortcut leaves alone.
public struct ExceptionApp: Codable, Hashable, Sendable {
    public var bundleID: String
    public var name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// An app the switcher treats specially.
public struct AppRule: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable {
        /// Runs in the background without windows, but is not offered then.
        case hideWhenNoWindows
        case alwaysHide
    }

    public var bundleID: String
    public var name: String
    public var mode: Mode

    public init(bundleID: String, name: String, mode: Mode) {
        self.bundleID = bundleID
        self.name = name
        self.mode = mode
    }

    /// Mail and Finder often run without windows; in ⌘⇥ they would only be in the way then.
    public static let defaults = [
        AppRule(bundleID: "com.apple.mail", name: "Mail", mode: .hideWhenNoWindows),
        AppRule(bundleID: "com.apple.finder", name: "Finder", mode: .hideWhenNoWindows)
    ]
}

/// The Window Switcher module.
public struct SwitcherSettings: Codable, Equatable, Sendable {
    public enum ShowOn: String, Codable, Sendable { case pointerScreen, activeWindowScreen, mainScreen }

    /// For a window on another AeroSpace workspace when no own command is set; `{id}` is the window id.
    public static let defaultFocusCommand = "aerospace focus --window-id {id}"

    public var enabled = true
    public var shortcuts = SwitcherShortcut.defaults
    /// Apps without windows show as a dimmed "No open windows" row (apps listed in `appRules` aside).
    public var showWindowlessApps = true
    public var appRules = AppRule.defaults
    /// A quick ⌘⇥ switches to the previous window without showing the list.
    public var quickSwitch = true
    public var showOn = ShowOn.pointerScreen
    public var aerospaceFocusCommand: String?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case enabled, shortcuts, showWindowlessApps, appRules, quickSwitch, showOn, aerospaceFocusCommand
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = SwitcherSettings()
        enabled = container.lenient(Bool.self, forKey: .enabled) ?? defaults.enabled
        shortcuts = container.lenientArray(SwitcherShortcut.self, forKey: .shortcuts) ?? defaults.shortcuts
        showWindowlessApps = container.lenient(Bool.self, forKey: .showWindowlessApps)
            ?? defaults.showWindowlessApps
        appRules = container.lenientArray(AppRule.self, forKey: .appRules) ?? defaults.appRules
        quickSwitch = container.lenient(Bool.self, forKey: .quickSwitch) ?? defaults.quickSwitch
        showOn = container.lenient(ShowOn.self, forKey: .showOn) ?? defaults.showOn
        aerospaceFocusCommand = container.lenient(String.self, forKey: .aerospaceFocusCommand)
    }
}
