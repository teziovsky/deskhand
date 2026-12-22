import Foundation
import DeskhandCore

/// Overrides the app's UI language through `AppleLanguages`; takes effect on the next launch.
nonisolated enum LanguageOverride {
    static func apply(_ language: AppLanguage, defaults: UserDefaults = .standard) {
        switch language {
        case .system: defaults.removeObject(forKey: "AppleLanguages")
        case .english: defaults.set(["en"], forKey: "AppleLanguages")
        case .polish: defaults.set(["pl"], forKey: "AppleLanguages")
        }
    }
}
