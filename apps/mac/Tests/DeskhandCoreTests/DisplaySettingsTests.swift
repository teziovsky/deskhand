import Foundation
import Testing
@testable import DeskhandCore

@Suite struct DisplaySettingsTests {
    @Test func defaultsMatchSpec() {
        let settings = DisplaySettings()
        #expect(!settings.linkBrightness)
        #expect(settings.keysTarget == .pointer)
        #expect(settings.showOverlay)
        #expect(settings.blueLight == DisplaySettings.BlueLight(enabled: false, strength: 0.65, off: []))
        #expect(settings.revertDelay == 15)
        #expect(settings.pendingRevert == nil)
    }

    @Test func oldFileDecodes() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"general": {}}"#.utf8))
        #expect(settings.displays == DisplaySettings())
        let partial = try JSONDecoder().decode(DisplaySettings.self, from: Data(#"{"linkBrightness": true}"#.utf8))
        #expect(partial.linkBrightness)
        #expect(partial.blueLight.strength == 0.65)
    }

    @Test func keyIsStableText() {
        #expect(DisplayKey(vendor: 0x610, model: 0xA05C, serial: 0).id == "610-a05c-0")
        #expect(DisplayKey(vendor: 0x6B3, model: 0x27C3, serial: 0x1234).id == "6b3-27c3-1234")
    }

    private func mode(_ width: Int, _ height: Int, scale: Int = 1, refresh: Int, depth: Int, notch: Bool = false)
        -> DisplayModeInfo {
        DisplayModeInfo(id: 0, width: width, height: height, pixelWidth: width * scale, pixelHeight: height * scale,
                        refresh: refresh, depth: depth, usable: true, hasNotch: notch)
    }

    @Test func filterDefaultsFollowTheDisplay() {
        let asus = [mode(2560, 1440, refresh: 144, depth: 10), mode(1920, 1080, refresh: 60, depth: 10)]
        #expect(ModeFilter.defaults(for: asus, builtIn: false)
            == ModeFilter(aspects: [.wide16x9], refreshRates: [144], depths: [10], hiDPI: true, loDPI: true))
        let builtIn = [mode(1512, 982, scale: 2, refresh: 120, depth: 10, notch: true),
                       mode(3024, 1964, refresh: 120, depth: 10, notch: true)]
        #expect(ModeFilter.defaults(for: builtIn, builtIn: true)
            == ModeFilter(aspects: [.notch], refreshRates: [120], depths: [10], hiDPI: true, loDPI: false))
    }

    @Test func anOrdinaryMonitorGetsItsOwnDefaults() {
        let office = [mode(1920, 1080, refresh: 60, depth: 8), mode(1280, 720, refresh: 60, depth: 8)]
        #expect(ModeFilter.defaults(for: office, builtIn: false)
            == ModeFilter(aspects: [.wide16x9], refreshRates: [60], depths: [8], hiDPI: true, loDPI: true))
    }

    @Test func anUltrawideMonitorIsNotFilteredAway() {
        let ultrawide = [mode(3440, 1440, refresh: 100, depth: 8), mode(2560, 1080, refresh: 100, depth: 8)]
        let filter = ModeFilter.defaults(for: ultrawide, builtIn: false)
        #expect(filter.aspects == [.other])
        #expect(ModeFiltering.filtered(ultrawide, by: filter, showAll: false).count == 2)
    }

    @Test func roundTrips() throws {
        var settings = DisplaySettings()
        settings.filters["610-a05c-0"] = ModeFilter(
            aspects: [.notch], refreshRates: [120], depths: [10], hiDPI: true, loDPI: false)
        settings.pendingRevert = DisplaySettings.PendingRevert(display: "610-a05c-0", modeNumber: 66)
        settings.blueLight.off = ["6b3-27c3-1234"]
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(DisplaySettings.self, from: data) == settings)
    }
}
