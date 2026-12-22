import Foundation
import Testing
@testable import DeskhandCore

/// What a new user gets, and that an existing settings file never turns into it.
@Suite struct FreshInstallTests {
    @Test func everyModuleIsOffAndNothingOpensAtLogin() {
        let settings = AppSettings.defaults
        #expect(AppModule.allCases.allSatisfy { !settings.isEnabled($0) })
        #expect(!settings.needsAccessibility)
        #expect(settings.general == GeneralSettings(language: .system, launchAtLogin: false))
    }

    @Test func theOnlyMouseProfileChangesNothing() {
        let profiles = AppSettings.defaults.mouse.profiles
        #expect(profiles.map(\.name) == ["Any mouse"])
        #expect(profiles[0].match == DeviceMatch(category: .mouse))
        #expect(profiles[0].pointer == PointerSettings())
        #expect(profiles[0].scroll == ScrollSettings())
        #expect(profiles[0].id == AppSettings.defaults.mouse.profiles[0].id)
        #expect(AppSettings.defaults.shelf.ignoredApps.isEmpty)
    }

    @Test func onlyModulesThatUseItAskForAccessibility() {
        func needs(_ module: AppModule) -> Bool {
            var settings = AppSettings.defaults
            settings.setEnabled(module, true)
            return settings.needsAccessibility
        }
        #expect(AppModule.allCases.filter(needs) == [.mouse, .displays, .switcher, .layouts])
        var settings = AppSettings.defaults
        settings.displays.enabled = true
        settings.displays.brightnessKeys = false
        #expect(!settings.needsAccessibility)
    }

    /// A file from before a module's switch existed: the module was running, so it keeps running.
    @Test func missingSwitchesInAnExistingFileMeanOn() throws {
        let settings = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"mouse": {}, "shelf": {}, "switcher": {}}"#.utf8))
        #expect(AppModule.allCases.allSatisfy { settings.isEnabled($0) })
        #expect(settings.general.launchAtLogin)
    }

    /// Settings made with the former defaults (modules on, device profiles, ignored apps) stay exactly as they were.
    @Test func anExistingSetUpSurvivesARoundTrip() throws {
        var settings = AppSettings(mouse: SampleMouse.settings)
        settings.shelf.ignoredApps = [IgnoredApp(bundleID: "com.example.a", name: "A")]
        settings.switcher.aerospaceFocusCommand = "focus {id}"
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data) == settings)
        let keys = try #require(JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
        for module in AppModule.allCases { #expect(keys[module.rawValue]?["enabled"] as? Bool == true) }
    }
}
