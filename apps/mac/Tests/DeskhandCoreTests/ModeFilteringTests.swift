import Testing
@testable import DeskhandCore

@Suite struct ModeFilteringTests {
    private func mode(_ id: Int32, _ width: Int, _ height: Int, scale: Int = 2, refresh: Int = 144, depth: Int = 10,
                      notch: Bool = false) -> DisplayModeInfo {
        DisplayModeInfo(id: id, width: width, height: height, pixelWidth: width * scale, pixelHeight: height * scale,
                        refresh: refresh, depth: depth, usable: true, hasNotch: notch)
    }

    private var asus: [DisplayModeInfo] {
        [
            mode(1, 2560, 1440, scale: 1), mode(2, 2560, 1440, scale: 1, refresh: 60),
            mode(3, 1920, 1080, scale: 1), mode(4, 1280, 720), mode(5, 1280, 720, scale: 1, depth: 8),
            mode(6, 1920, 1200, scale: 1), mode(7, 1920, 1080, scale: 1)
        ]
    }

    @Test func aspectsAreRecognised() {
        #expect(mode(1, 2560, 1440).aspect == .wide16x9)
        #expect(mode(1, 1440, 900).aspect == .wide16x10)
        #expect(mode(1, 1800, 1169, notch: true).aspect == .notch)
        #expect(mode(1, 1800, 1169, notch: false).aspect == .other)
        #expect(mode(1, 1024, 768).aspect == .other)
    }

    @Test func asusDefaultsShow144Hz10BitBothDPIs() {
        let shown = ModeFiltering.filtered(asus, by: .defaults(for: asus, builtIn: false), showAll: false)
        #expect(shown.map(\.id) == [4, 1, 3])
    }

    @Test func builtInDefaultsShowNotchProMotionHiDPI() {
        let modes = [
            mode(1, 1800, 1169, refresh: 120, notch: true), mode(2, 1800, 1125, refresh: 120, notch: true),
            mode(3, 1512, 982, refresh: 120, notch: true), mode(4, 1512, 982, refresh: 60, notch: true),
            mode(5, 3024, 1964, scale: 1, refresh: 120, notch: true)
        ]
        let shown = ModeFiltering.filtered(modes, by: .defaults(for: modes, builtIn: true), showAll: false)
        #expect(shown.map(\.id) == [1, 3])
    }

    @Test func showAllShowsEverythingOnce() {
        let shown = ModeFiltering.filtered(asus, by: .defaults(for: asus, builtIn: false), showAll: true)
        #expect(shown.count == 6)  // 3 and 7 are the same mode
        #expect(shown.first?.hiDPI == true)
    }

    @Test func notchPairsWith16by10() {
        let notch = mode(1, 1512, 982, refresh: 120, notch: true)
        let wide = mode(2, 1512, 945, refresh: 120, notch: true)
        let other = mode(3, 1512, 945, refresh: 60, notch: true)
        #expect(ModeFiltering.notchPartner(of: notch, in: [notch, wide, other]) == wide)
        #expect(ModeFiltering.notchPartner(of: wide, in: [notch, wide, other]) == notch)
        #expect(ModeFiltering.notchPartner(of: other, in: [notch, wide, other]) == nil)
    }
}
