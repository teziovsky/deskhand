import AppKit
import ApplicationServices

/// Accessibility helpers for windows: ids, titles, tabs and the actions the switcher offers.
nonisolated enum AXWindows {
    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    /// `_AXUIElementGetWindow` (private, used by every window manager): the CGWindowID of an AX window.
    private static let getWindow: GetWindow? = {
        dlsym(dlopen(nil, RTLD_NOW), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: GetWindow.self) }
    }()

    /// The longest any Accessibility call may wait for another app. The system default is 6 s, and calls made
    /// on the main thread (focus tracking, window actions, layouts) would freeze this app, and the keys its
    /// event taps hold, for as long as a hung app in front did not answer.
    static let messagingTimeout: Float = 0.5

    /// Applies `messagingTimeout` to every Accessibility call of this process (the system-wide element sets
    /// the process default; an element's own shorter timeout still wins).
    static func limitMessagingTimeout() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), messagingTimeout)
    }

    static func windowID(_ window: AXUIElement) -> UInt32? {
        var id: CGWindowID = 0
        guard let getWindow, getWindow(window, &id) == .success, id != 0 else { return nil }
        return id
    }

    static func value(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = value(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement) // swiftlint:disable:this force_cast
    }

    /// Accessibility calls into this app's own windows are answered in-process, running AppKit on the calling
    /// thread: off the main thread that crashes ("Must only be used from the main thread").
    static func isReachable(pid: pid_t) -> Bool {
        pid != ProcessInfo.processInfo.processIdentifier || Thread.isMainThread
    }

    static func windows(pid: pid_t) -> [AXUIElement] {
        guard isReachable(pid: pid) else { return [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        return value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    }

    static func window(pid: pid_t, id: UInt32) -> AXUIElement? {
        windows(pid: pid).first { windowID($0) == id }
    }

    static func title(_ window: AXUIElement) -> String {
        value(window, kAXTitleAttribute) as? String ?? ""
    }

    static func subrole(_ window: AXUIElement) -> String? {
        value(window, kAXSubroleAttribute) as? String
    }

    static func isStandard(_ window: AXUIElement) -> Bool {
        subrole(window) == kAXStandardWindowSubrole
    }

    static func isMinimized(_ window: AXUIElement) -> Bool {
        (value(window, kAXMinimizedAttribute) as? Bool) ?? false
    }

    /// Native macOS tabs: a tab group child whose tabs are radio buttons; 1 when the window has no tabs.
    static func tabCount(_ window: AXUIElement) -> Int {
        let children = value(window, kAXChildrenAttribute) as? [AXUIElement] ?? []
        guard let group = children.first(where: { (value($0, kAXRoleAttribute) as? String) == kAXTabGroupRole })
        else { return 1 }
        let tabs = value(group, kAXTabsAttribute) as? [AXUIElement]
            ?? (value(group, kAXChildrenAttribute) as? [AXUIElement] ?? [])
                .filter { (value($0, kAXRoleAttribute) as? String) == kAXRadioButtonRole }
        return max(tabs.count, 1)
    }

    @discardableResult
    static func close(_ window: AXUIElement) -> Bool {
        guard let button = element(window, kAXCloseButtonAttribute) else { return false }
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }

    @discardableResult
    static func setMinimized(_ window: AXUIElement, _ minimized: Bool) -> Bool {
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, minimized as CFBoolean) == .success
    }

    @discardableResult
    static func toggleFullScreen(_ window: AXUIElement) -> Bool {
        let current = (value(window, "AXFullScreen") as? Bool) ?? false
        return AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, (!current) as CFBoolean) == .success
    }

    /// Unminimizes, unhides and raises the window within its app; false when it is gone. The caller activates the app.
    static func bringForward(pid: pid_t, id: UInt32) -> Bool {
        guard let window = window(pid: pid, id: id) else { return false }
        if isMinimized(window) { setMinimized(window, false) }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(app, kAXHiddenAttribute as CFString, kCFBooleanFalse)
        raise(window)
        return true
    }

    /// Brings the window to the front of its app (the app is activated separately).
    static func raise(_ window: AXUIElement) {
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }

    /// Moves and resizes a window; `rect` is in Accessibility coordinates (y = 0 at the top of the main screen).
    /// Size, position, size again: a window too big for its current screen would refuse the first size.
    @discardableResult
    static func setFrame(_ window: AXUIElement, _ rect: CGRect) -> Bool {
        var origin = rect.origin
        var size = rect.size
        guard let position = AXValueCreate(.cgPoint, &origin), let extent = AXValueCreate(.cgSize, &size) else {
            return false
        }
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
        let moved = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        let sized = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
        return moved == .success && sized == .success
    }
}
