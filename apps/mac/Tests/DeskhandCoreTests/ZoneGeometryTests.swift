import CoreGraphics
import Testing
import DeskhandCore

@Suite struct ZoneGeometryTests {
    /// 1512×982 built-in, menu bar 37 pt, no Dock.
    let visible = CGRect(x: 0, y: 0, width: 1512, height: 945)

    @Test func fullAndHalvesInVisibleArea() {
        #expect(ZoneGeometry.frame(zone: .full, in: visible) == visible)
        #expect(ZoneGeometry.frame(zone: .left, in: visible) == CGRect(x: 0, y: 0, width: 756, height: 945))
        #expect(ZoneGeometry.frame(zone: .right, in: visible) == CGRect(x: 756, y: 0, width: 756, height: 945))
        #expect(ZoneGeometry.frame(zone: .keep, in: visible) == nil)
        // Top-left quarter: y counts from the top.
        let quarter = ZoneGeometry.frame(zone: .frame(x: 0, y: 0, width: 0.5, height: 0.5), in: visible)
        #expect(quarter == CGRect(x: 0, y: 472, width: 756, height: 473))
    }

    @Test func snapThresholds() {
        #expect(ZoneGeometry.zone(for: visible.insetBy(dx: 20, dy: 10), in: visible, snap: true) == .full)
        let left = CGRect(x: 0, y: 0, width: 740, height: 930)
        #expect(ZoneGeometry.zone(for: left, in: visible, snap: true) == .left)
        let right = CGRect(x: 1512 - 760, y: 5, width: 760, height: 940)
        #expect(ZoneGeometry.zone(for: right, in: visible, snap: true) == .right)
        // Half width but in the middle: not a half.
        let middle = CGRect(x: 378, y: 0, width: 756, height: 945)
        if case .frame = ZoneGeometry.zone(for: middle, in: visible, snap: true) {} else {
            Issue.record("middle half should stay a frame")
        }
        // Too short for a half.
        let short = CGRect(x: 0, y: 0, width: 756, height: 600)
        if case .frame = ZoneGeometry.zone(for: short, in: visible, snap: true) {} else {
            Issue.record("short half should stay a frame")
        }
    }

    @Test func noSnapKeepsFrame() {
        let zone = ZoneGeometry.zone(for: visible, in: visible, snap: false)
        #expect(zone == .frame(x: 0, y: 0, width: 1, height: 1))
        let window = CGRect(x: 151.2, y: 94.5, width: 756, height: 472.5)
        let back = ZoneGeometry.frame(zone: ZoneGeometry.zone(for: window, in: visible, snap: false), in: visible)
        #expect(back == CGRect(x: 151, y: 94, width: 756, height: 473))
    }

    @Test func axFrameOnSecondScreen() {
        // Main 1512×982 at origin; external 2560×1440 above it (AppKit y 982…2422).
        let external = CGRect(x: -500, y: 982, width: 2560, height: 1440)
        let ax = ZoneGeometry.axRect(fromAppKit: external, mainHeight: 982)
        #expect(ax == CGRect(x: -500, y: -1440, width: 2560, height: 1440))
        #expect(ZoneGeometry.appKitRect(fromAX: ax, mainHeight: 982) == external)
        let onMain = CGRect(x: 0, y: 0, width: 756, height: 945)
        #expect(ZoneGeometry.axRect(fromAppKit: onMain, mainHeight: 982).minY == 37)
    }
}
