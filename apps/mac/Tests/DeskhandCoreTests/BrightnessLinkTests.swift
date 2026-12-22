import Testing
@testable import DeskhandCore

@Suite struct BrightnessLinkTests {
    @Test func stepsSnapToSixteenths() {
        #expect(BrightnessLink.step(0.5, up: true, fine: false) == 0.5625)
        #expect(BrightnessLink.step(0.53, up: true, fine: false) == 0.5625)
        #expect(BrightnessLink.step(0.53, up: false, fine: false) == 0.5)
        #expect(BrightnessLink.step(1, up: true, fine: false) == 1)
        #expect(BrightnessLink.step(0, up: false, fine: false) == 0)
    }

    @Test func fineStepsAreSixtyFourths() {
        #expect(BrightnessLink.step(0.5, up: true, fine: true) == 0.515625)
    }
}
