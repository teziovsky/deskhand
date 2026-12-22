import Foundation

public enum AppLanguage: String, Codable, Equatable, Sendable {
    case system, english, polish
}

public struct GeneralSettings: Codable, Equatable, Sendable {
    public var language: AppLanguage
    public var launchAtLogin: Bool

    public init(language: AppLanguage = .system, launchAtLogin: Bool = true) {
        self.language = language
        self.launchAtLogin = launchAtLogin
    }

    private enum CodingKeys: String, CodingKey { case language, launchAtLogin }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        language = container.lenient(AppLanguage.self, forKey: .language) ?? .system
        launchAtLogin = container.lenient(Bool.self, forKey: .launchAtLogin) ?? true
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var general: GeneralSettings
    public var mouse: MouseSettings
    public var shelf: ShelfSettings
    public var displays: DisplaySettings
    public var switcher: SwitcherSettings
    public var layouts: LayoutSettings

    public init(
        general: GeneralSettings = GeneralSettings(), mouse: MouseSettings = MouseSettings.defaults,
        shelf: ShelfSettings = ShelfSettings(), displays: DisplaySettings = DisplaySettings(),
        switcher: SwitcherSettings = SwitcherSettings(), layouts: LayoutSettings = LayoutSettings()
    ) {
        self.general = general
        self.mouse = mouse
        self.shelf = shelf
        self.displays = displays
        self.switcher = switcher
        self.layouts = layouts
    }

    /// A new user's settings: every module off until they turn it on, and nothing opens at login. A settings file
    /// without some of these keys means something else: there a missing switch is on, as `init(from:)` reads it.
    public static let defaults: AppSettings = {
        var settings = AppSettings(general: GeneralSettings(launchAtLogin: false))
        for module in AppModule.allCases { settings.setEnabled(module, false) }
        return settings
    }()

    private enum CodingKeys: String, CodingKey { case general, mouse, shelf, displays, switcher, layouts }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        general = container.lenient(GeneralSettings.self, forKey: .general) ?? GeneralSettings()
        mouse = container.lenient(MouseSettings.self, forKey: .mouse) ?? MouseSettings.defaults
        shelf = container.lenient(ShelfSettings.self, forKey: .shelf) ?? ShelfSettings()
        displays = container.lenient(DisplaySettings.self, forKey: .displays) ?? DisplaySettings()
        switcher = container.lenient(SwitcherSettings.self, forKey: .switcher) ?? SwitcherSettings()
        layouts = container.lenient(LayoutSettings.self, forKey: .layouts) ?? LayoutSettings()
    }

    /// Returns a copy with every numeric value clamped to its valid range.
    public func normalized() -> AppSettings {
        var copy = self
        copy.mouse.profiles = mouse.profiles.map { $0.normalized() }
        copy.displays.blueLight.strength = min(max(displays.blueLight.strength, 0), 1)
        copy.layouts = layouts.normalized()
        return copy
    }
}
