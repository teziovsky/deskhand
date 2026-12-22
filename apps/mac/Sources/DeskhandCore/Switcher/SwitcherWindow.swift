import Foundation

/// A window (or an app without windows) the switcher can offer.
public struct SwitcherWindow: Equatable, Sendable {
    /// The CGWindowID (= AeroSpace's window id); for an app without windows, a stable id with the top bit set.
    public var id: UInt32
    public var pid: Int32
    public var bundleID: String
    public var appName: String
    public var title: String
    /// AeroSpace workspace name, or nil without AeroSpace.
    public var desktop: String?
    /// On a desktop shown on some screen now (AeroSpace: workspace visible; macOS: on screen).
    public var desktopVisible: Bool
    /// Drawn on a screen right now (a background tab or a hidden workspace's window is not).
    public var isOnScreen: Bool
    public var isMinimized: Bool
    public var appHidden: Bool
    /// Native tabs in this window (1 = none).
    public var tabCount: Int
    public var screenID: UInt32?
    public var isWindowlessApp: Bool
    /// Short note shown in the "all desktops" list without AeroSpace: "min", "hidden", "other".
    public var badge: String?

    public init(
        id: UInt32, pid: Int32, bundleID: String, appName: String, title: String, desktop: String? = nil,
        desktopVisible: Bool = true, isOnScreen: Bool = true, isMinimized: Bool = false, appHidden: Bool = false,
        tabCount: Int = 1, screenID: UInt32? = nil, isWindowlessApp: Bool = false, badge: String? = nil
    ) {
        self.id = id
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.desktop = desktop
        self.desktopVisible = desktopVisible
        self.isOnScreen = isOnScreen
        self.isMinimized = isMinimized
        self.appHidden = appHidden
        self.tabCount = tabCount
        self.screenID = screenID
        self.isWindowlessApp = isWindowlessApp
        self.badge = badge
    }

    /// The "No open windows" row of a running app.
    public static func windowlessApp(pid: Int32, bundleID: String, appName: String) -> SwitcherWindow {
        SwitcherWindow(
            id: windowlessID(bundleID), pid: pid, bundleID: bundleID, appName: appName, title: "",
            isOnScreen: false, isWindowlessApp: true)
    }

    /// FNV-1a of the bundle id with the top bit set: real window ids stay far below it.
    static func windowlessID(_ bundleID: String) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        for byte in bundleID.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return hash | 0x8000_0000
    }
}

/// What the list depends on besides the windows.
public struct SwitcherContext: Sendable {
    public var activeBundleID: String?
    public var pointerScreenID: UInt32?
    public var activeWindowScreenID: UInt32?
    /// Window ids, most recently used first.
    public var mru: [UInt32]
    /// Bundle ids, most recently activated first (orders the apps without windows).
    public var appActivationOrder: [String]

    public init(
        activeBundleID: String?, pointerScreenID: UInt32?, activeWindowScreenID: UInt32?, mru: [UInt32],
        appActivationOrder: [String]
    ) {
        self.activeBundleID = activeBundleID
        self.pointerScreenID = pointerScreenID
        self.activeWindowScreenID = activeWindowScreenID
        self.mru = mru
        self.appActivationOrder = appActivationOrder
    }
}
