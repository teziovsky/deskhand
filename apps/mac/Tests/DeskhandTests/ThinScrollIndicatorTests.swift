import Testing
@testable import DeskhandApp

@MainActor @Suite struct ThinScrollIndicatorTests {
    @Test func noThumbWhenEverythingFits() {
        #expect(ThinScrollIndicator.thumb(content: 300, container: 300, offset: 0) == nil)
    }

    @Test func thumbFollowsTheScrollFromTopToBottom() throws {
        let top = try #require(ThinScrollIndicator.thumb(content: 1000, container: 500, offset: 0))
        let bottom = try #require(ThinScrollIndicator.thumb(content: 1000, container: 500, offset: 500))
        #expect(top.position == ThinScrollIndicator.inset)
        #expect(bottom.position + bottom.length == 500 - ThinScrollIndicator.inset)
        #expect(abs(top.length - (500 - 2 * ThinScrollIndicator.inset) / 2) < 0.001)
    }

    @Test func aLongListStillHasAThumbYouCanSee() throws {
        let thumb = try #require(ThinScrollIndicator.thumb(content: 100_000, container: 400, offset: 0))
        #expect(thumb.length == ThinScrollIndicator.minimumLength)
    }
}
