import Foundation
import Testing
import DeskhandCore

@Suite struct LayoutMatcherTests {
    static let builtIn = LayoutDisplay(
        key: DisplayKey(vendor: 0x610, model: 0xa05c, serial: 0), name: "Built-in", isBuiltIn: true,
        width: 1512, height: 982)
    static let asus = LayoutDisplay(
        key: DisplayKey(vendor: 0x6b3, model: 0x27f1, serial: 1), name: "PA278CGV", isBuiltIn: false,
        width: 2560, height: 1440)
    static let dell = LayoutDisplay(
        key: DisplayKey(vendor: 0x10ac, model: 0x1, serial: 7), name: "Dell", isBuiltIn: false,
        width: 1920, height: 1080)

    static func twin(_ index: Int) -> LayoutDisplay {
        LayoutDisplay(
            key: DisplayKey(vendor: 9, model: 9, serial: 0), index: index, name: "Twin", isBuiltIn: false,
            width: 1920, height: 1080)
    }

    @Test func exactMatch() throws {
        let layout = WindowLayout(name: "W", variants: [
            LayoutVariant(displays: [Self.builtIn]),
            LayoutVariant(displays: [Self.asus, Self.builtIn])
        ])
        let match = try #require(LayoutMatcher.match(current: [Self.builtIn, Self.asus], layout: layout))
        #expect(match.exact)
        #expect(match.variant.displays == [Self.asus, Self.builtIn])
        #expect(match.displayMap == [0: 1, 1: 0])
    }

    @Test func closestMatchSameCountAndBuiltIn() throws {
        let layout = WindowLayout(name: "W", variants: [LayoutVariant(displays: [Self.asus, Self.builtIn])])
        let match = try #require(LayoutMatcher.match(current: [Self.dell, Self.builtIn], layout: layout))
        #expect(!match.exact)
        #expect(match.displayMap == [0: 0, 1: 1])
        // Different built-in presence: no match.
        #expect(LayoutMatcher.match(current: [Self.dell, Self.asus], layout: layout) == nil)
    }

    @Test func closestPairsBuiltInToBuiltIn() throws {
        // Variant: built-in on the left; now: built-in on the right.
        let layout = WindowLayout(name: "W", variants: [LayoutVariant(displays: [Self.builtIn, Self.asus])])
        let match = try #require(LayoutMatcher.match(current: [Self.dell, Self.builtIn], layout: layout))
        #expect(match.displayMap == [0: 1, 1: 0])
    }

    @Test func noMatchWithFallbackNone() {
        let layout = WindowLayout(
            name: "W", variants: [LayoutVariant(displays: [Self.asus, Self.builtIn])], fallback: .none)
        #expect(LayoutMatcher.match(current: [Self.dell, Self.builtIn], layout: layout) == nil)
        #expect(LayoutMatcher.match(current: [Self.builtIn], layout: layout) == nil)
    }

    @Test func identicalMonitorsPairByIndex() throws {
        let layout = WindowLayout(name: "W", variants: [LayoutVariant(displays: [Self.twin(1), Self.twin(0)])])
        let match = try #require(LayoutMatcher.match(current: [Self.twin(0), Self.twin(1)], layout: layout))
        #expect(match.exact)
        #expect(match.displayMap == [0: 1, 1: 0])
    }

    @Test func prefersExactOverClosest() throws {
        let layout = WindowLayout(name: "W", variants: [
            LayoutVariant(displays: [Self.dell, Self.builtIn]),
            LayoutVariant(displays: [Self.asus, Self.builtIn])
        ])
        let match = try #require(LayoutMatcher.match(current: [Self.asus, Self.builtIn], layout: layout))
        #expect(match.exact)
        #expect(match.variant.displays.first == Self.asus)
    }
}
