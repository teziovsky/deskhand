import CoreGraphics
import Testing
@testable import DeskhandApp

@Suite struct HelperBelowIconTests {
    private let left = CGRect(x: 0, y: 0, width: 2560, height: 1410)
    private let right = CGRect(x: 2560, y: 0, width: 2560, height: 1440)
    private let size = CGSize(width: 320, height: 246)

    @Test func centredUnderTheIcon() {
        let icon = CGRect(x: 4420, y: 1410, width: 24, height: 30)
        let frame = HelperPlacement.belowIcon(helperSize: size, icon: icon, screens: [left, right], main: left)
        #expect(frame.midX == icon.midX)
        #expect(frame.maxY == icon.minY - HelperPlacement.gap)
    }

    @Test func keptOnTheScreenNearItsEdge() {
        let icon = CGRect(x: 5100, y: 1410, width: 20, height: 30)
        let frame = HelperPlacement.belowIcon(helperSize: size, icon: icon, screens: [left, right], main: left)
        #expect(right.contains(frame))
        #expect(frame.maxX == right.maxX - HelperPlacement.margin)
    }

    @Test func centreOfTheMainScreenWithoutAnIcon() {
        let frame = HelperPlacement.belowIcon(helperSize: size, icon: nil, screens: [left, right], main: left)
        #expect(frame.midX == left.midX)
        #expect(frame.midY == left.midY)
    }
}
