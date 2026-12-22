import CoreGraphics
import Testing
import DeskhandCore

@Suite struct ZonePresetTests {
    private let visible = CGRect(x: 0, y: 0, width: 2400, height: 1200)

    @Test func everyPresetIsADifferentPlaceOnTheDisplay() {
        let rects = ZonePreset.allCases.compactMap(\.zone.unitRect)
        #expect(rects.count == ZonePreset.allCases.count)
        for rect in rects {
            #expect(rect.x >= 0 && rect.y >= 0 && rect.x + rect.width <= 1.0001 && rect.y + rect.height <= 1.0001)
        }
        for preset in ZonePreset.allCases {
            #expect(ZonePreset.matching(preset.zone) == preset)
        }
    }

    @Test func thirdsAndQuartersBecomeTheirFrames() {
        #expect(ZoneGeometry.frame(zone: ZonePreset.leftTwoThirds.zone, in: visible)
            == CGRect(x: 0, y: 0, width: 1600, height: 1200))
        #expect(ZoneGeometry.frame(zone: ZonePreset.rightThird.zone, in: visible)
            == CGRect(x: 1600, y: 0, width: 800, height: 1200))
        // AppKit: the top-right quarter is the upper half.
        #expect(ZoneGeometry.frame(zone: ZonePreset.topRight.zone, in: visible)
            == CGRect(x: 1200, y: 600, width: 1200, height: 600))
    }

    @Test func aFrameThatIsAHalfOrTheWholeDisplayTakesItsName() {
        #expect(Zone.frame(x: 0, y: 0, width: 1, height: 1).canonical == .full)
        #expect(Zone.frame(x: 0.5, y: 0, width: 0.5, height: 1).canonical == .right)
        #expect(Zone.frame(x: 0, y: 0, width: 0.62, height: 1).canonical == .frame(x: 0, y: 0, width: 0.62, height: 1))
        #expect(Zone.keep.canonical == .keep)
        #expect(Zone.left.isSamePlace(as: .frame(x: 0, y: 0, width: 0.5, height: 1)))
        #expect(!Zone.keep.isSamePlace(as: .full))
    }

    @Test func aRectIsKeptOnTheDisplay() {
        let wide = Zone.UnitRect(x: 0.8, y: 0, width: 0.6, height: 2).clamped()
        #expect(abs(wide.width - 0.2) < 0.0001)
        #expect(wide.height == 1)
        let tiny = Zone.UnitRect(x: 1, y: -1, width: 0, height: 0).clamped()
        #expect(tiny.x == 0.95 && tiny.y == 0)
        #expect(abs(tiny.width - 0.05) < 0.0001 && tiny.height == 0.05)
    }
}
