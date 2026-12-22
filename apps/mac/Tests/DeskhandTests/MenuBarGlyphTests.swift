import AppKit
import Testing
import DeskhandCore
@testable import DeskhandApp

@MainActor
struct MenuBarGlyphTests {
    /// The glyph at 2x, as the menu bar draws it.
    private func render(_ image: NSImage) throws -> NSBitmapImageRep {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 36, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = NSSize(width: 18, height: 18)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// Alpha at a point of the 18 pt glyph, top-left origin.
    private func alpha(_ rep: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> CGFloat {
        rep.colorAt(x: Int(x * 2), y: Int(y * 2))?.alphaComponent ?? 0
    }

    /// It looked smaller than the other icons. 18 pt like them, drawn tall and centred.
    @Test(arguments: [false, true])
    func glyphIsAnEighteenPointTemplateFilledAndCentred(attention: Bool) throws {
        let image = MenuBarGlyph.image(attention: attention)
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: 18, height: 18))
        let rep = try render(image)
        let rows = (0..<36).filter { y in
            (0..<36).contains { x in (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.3 }
        }
        let top = try #require(rows.first), bottom = try #require(rows.last)
        #expect(bottom - top + 1 >= 30)  // at least 15 pt of the 18
        #expect(abs((top + bottom) - 35) <= 2)  // centred within 1 pt
    }

    @Test func threeTilesAndAPointerWithAGapAroundIt() throws {
        let rep = try render(MenuBarGlyph.image())
        #expect(alpha(rep, 4, 4) > 0.9)  // top-left tile
        #expect(alpha(rep, 13, 4) > 0.9)  // top-right tile
        #expect(alpha(rep, 4, 13) > 0.9)  // bottom-left tile
        #expect(alpha(rep, 10.5, 10.5) > 0.9)  // pointer
        #expect(alpha(rep, 8.25, 4) < 0.1)  // between the tiles
        #expect(alpha(rep, 7.25, 10.5) < 0.5)  // the tile is cut back around the pointer
        #expect(alpha(rep, 16, 16) < 0.1)  // nothing behind the pointer
    }

    @Test func attentionGlyphLeavesTheDotItsPlace() throws {
        let rep = try render(MenuBarGlyph.image(attention: true))
        let dot = MenuBarGlyph.attentionDotCenter, radius = MenuBarGlyph.attentionDotSize / 2
        for (x, y) in [(0, 0), (-radius, 0), (radius, 0), (0, -radius), (0, radius)] {
            #expect(alpha(rep, dot.x + x, dot.y + y) < 0.1)
        }
        #expect(alpha(rep, 10.5, 10.5) > 0.9)  // the pointer stays
    }

    @Test func attentionDotFollowsTheFlag() {
        let controller = StatusItemController(
            openSettings: {}, grantAccess: {}, showShelf: {}, dropOnIcon: { _ in false })
        #expect(controller.attentionDotIsVisible == false)
        controller.showsAttentionDot = true
        #expect(controller.attentionDotIsVisible)
    }

    /// The dot takes the top-right tile's place, so the glyph has to change with it.
    @Test func glyphMakesRoomForTheDotOnlyWhileItShows() throws {
        let controller = StatusItemController(
            openSettings: {}, grantAccess: {}, showShelf: {}, dropOnIcon: { _ in false })
        let dot = MenuBarGlyph.attentionDotCenter
        #expect(alpha(try render(#require(controller.icon)), dot.x, dot.y) > 0.9)
        controller.update(needsAttention: true)
        #expect(alpha(try render(#require(controller.icon)), dot.x, dot.y) < 0.1)
        controller.update(needsAttention: false)
        #expect(alpha(try render(#require(controller.icon)), dot.x, dot.y) > 0.9)
    }
}

@MainActor @Suite struct DisplayMenuTextTests {
    private func mode(_ width: Int, _ height: Int, refresh: Int, depth: Int = 10, scale: Int = 1)
        -> DisplayModeInfo {
        DisplayModeInfo(id: 0, width: width, height: height, pixelWidth: width * scale, pixelHeight: height * scale,
                        refresh: refresh, depth: depth, usable: true, hasNotch: false)
    }

    @Test func menuModeValuesLikeTheMockup() {
        #expect(DisplayText.menuValue(mode(2560, 1440, refresh: 144), builtIn: false)
            == "2560 × 1440 · 144 Hz · 10-bit")
        #expect(DisplayText.menuValue(mode(1512, 982, refresh: 120, scale: 2), builtIn: true)
            == "1512 × 982 · ProMotion")
        #expect(DisplayText.menuValue(mode(1920, 1080, refresh: 60, depth: 8), builtIn: false) == "1920 × 1080 · 60 Hz")
    }
}
