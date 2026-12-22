import Foundation

/// A part of the app that can be switched off as a whole; its settings stay when it is off.
public enum AppModule: String, CaseIterable, Sendable {
    case mouse, displays, shelf, switcher, layouts
}

extension AppSettings {
    public func isEnabled(_ module: AppModule) -> Bool {
        switch module {
        case .mouse: mouse.enabled
        case .displays: displays.enabled
        case .shelf: shelf.enabled
        case .switcher: switcher.enabled
        case .layouts: layouts.enabled
        }
    }

    /// Some module that is on does nothing without macOS's Accessibility permission (the Shelf works without it).
    public var needsAccessibility: Bool {
        mouse.enabled || switcher.enabled || layouts.enabled || (displays.enabled && displays.brightnessKeys)
    }

    public mutating func setEnabled(_ module: AppModule, _ on: Bool) {
        switch module {
        case .mouse: mouse.enabled = on
        case .displays: displays.enabled = on
        case .shelf: shelf.enabled = on
        case .switcher: switcher.enabled = on
        case .layouts: layouts.enabled = on
        }
    }
}
