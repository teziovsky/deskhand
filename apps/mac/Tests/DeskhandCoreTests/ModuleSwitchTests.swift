import Foundation
import Testing
import DeskhandCore

@Suite struct ModuleSwitchTests {
    @Test func missingEnabledKeyMeansOn() throws {
        let json = #"{"mouse":{"profiles":[]},"shelf":{},"displays":{}}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        for module in AppModule.allCases {
            #expect(settings.isEnabled(module))
        }
    }

    @Test func enabledRoundTrips() throws {
        var settings = AppSettings()
        settings.setEnabled(.shelf, false)
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(!decoded.isEnabled(.shelf))
        #expect(decoded.isEnabled(.mouse))
        #expect(decoded.isEnabled(.displays))
        #expect((String(bytes: data, encoding: .utf8) ?? "").contains(#""enabled":false"#))
    }

    @Test func setEnabledTouchesOnlyThatModule() {
        var settings = AppSettings()
        settings.setEnabled(.displays, false)
        #expect(!settings.displays.enabled)
        #expect(settings.mouse.enabled)
        #expect(settings.shelf.enabled)
        settings.setEnabled(.displays, true)
        #expect(settings == AppSettings())
    }
}
