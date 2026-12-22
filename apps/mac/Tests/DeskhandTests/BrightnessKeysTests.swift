import Testing
@testable import DeskhandApp

@Suite struct BrightnessKeysTests {
    @Test func decodesUpAndDown() {
        #expect(BrightnessKeys.decode(subtype: 8, data1: (2 << 16) | (0xA << 8)) == .init(up: true, isDown: true))
        #expect(BrightnessKeys.decode(subtype: 8, data1: (3 << 16) | (0xA << 8)) == .init(up: false, isDown: true))
    }

    @Test func ignoresKeyUpAndOtherKeys() {
        #expect(BrightnessKeys.decode(subtype: 8, data1: (2 << 16) | (0xB << 8)) == .init(up: true, isDown: false))
        #expect(BrightnessKeys.decode(subtype: 8, data1: (0 << 16) | (0xA << 8)) == nil)  // volume up
        #expect(BrightnessKeys.decode(subtype: 7, data1: (2 << 16) | (0xA << 8)) == nil)
    }
}
