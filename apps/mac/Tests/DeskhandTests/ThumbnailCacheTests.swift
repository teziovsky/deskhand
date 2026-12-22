import CoreGraphics
import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class ThumbnailCacheTests {
    private var captures: [UInt32] = []
    private var failing: Set<UInt32> = []

    private func image() -> CGImage {
        let context = CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 40,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }

    private func make(limit: Int = 1 << 20, debounce: Duration = .seconds(1)) -> ThumbnailCache {
        ThumbnailCache(capture: { [unowned self] ids, _ in
            captures += ids
            return Dictionary(uniqueKeysWithValues: ids.filter { !failing.contains($0) }.map { ($0, image()) })
        }, byteLimit: limit, debounce: debounce)
    }

    @Test func evictsLeastRecentlyUsedOverLimit() async {
        let cache = make(limit: 800)
        await cache.refresh(ids: [1, 2], size: CGSize(width: 10, height: 10))
        _ = cache.image(for: 1)
        await cache.refresh(ids: [3], size: CGSize(width: 10, height: 10))
        #expect(cache.image(for: 1) != nil)
        #expect(cache.image(for: 2) == nil)
        #expect(cache.image(for: 3) != nil)
    }

    @Test func failedCaptureKeepsOldImage() async {
        let cache = make()
        await cache.refresh(ids: [1], size: CGSize(width: 10, height: 10))
        let first = cache.image(for: 1)?.date
        failing = [1]
        await cache.refresh(ids: [1], size: CGSize(width: 10, height: 10))
        #expect(cache.image(for: 1)?.date == first)
        #expect(first != nil)
    }

    @Test func captureLaterDebounces() async throws {
        let cache = make(debounce: .milliseconds(40))
        cache.captureLater(5, size: CGSize(width: 10, height: 10))
        cache.captureLater(5, size: CGSize(width: 10, height: 10))
        cache.captureLater(5, size: CGSize(width: 10, height: 10))
        // Wait for the one capture (the suite may run slowly), then a bit more to catch a second one.
        for _ in 0..<50 where captures.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(captures.filter { $0 == 5 }.count == 1)
    }

    @Test func clearEmpties() async {
        let cache = make()
        await cache.refresh(ids: [1], size: CGSize(width: 10, height: 10))
        cache.clear()
        #expect(cache.image(for: 1) == nil)
    }
}

@MainActor @Suite struct SwitcherPanelPlacementTests {
    private let screens: [(id: UInt32, frame: CGRect)] = [
        (1, CGRect(x: 0, y: 0, width: 1512, height: 945)),
        (2, CGRect(x: 1512, y: 0, width: 2560, height: 1410))
    ]

    @Test func panelCentersOnPointerScreen() {
        let frame = SwitcherPanelPlacement.frame(
            size: CGSize(width: 660, height: 400), showOn: .pointerScreen, screens: screens,
            pointer: CGPoint(x: 2000, y: 500), activeWindowScreen: nil)
        #expect(frame == CGRect(x: 1512 + (2560 - 660) / 2, y: (1410 - 400) / 2, width: 660, height: 400))
    }

    @Test func panelUsesMainScreenWhenPointerOffscreen() {
        let frame = SwitcherPanelPlacement.frame(
            size: CGSize(width: 660, height: 400), showOn: .pointerScreen, screens: screens,
            pointer: CGPoint(x: -50, y: -50), activeWindowScreen: nil)
        #expect(frame.midX == 756)
    }

    @Test func activeWindowScreen() {
        let frame = SwitcherPanelPlacement.frame(
            size: CGSize(width: 100, height: 100), showOn: .activeWindowScreen, screens: screens,
            pointer: .zero, activeWindowScreen: 2)
        #expect(abs(frame.midX - 2792) < 0.001)
    }

    @Test func tallerThanScreenIsClamped() {
        let frame = SwitcherPanelPlacement.frame(
            size: CGSize(width: 660, height: 2000), showOn: .mainScreen, screens: screens,
            pointer: .zero, activeWindowScreen: nil)
        #expect(frame.height <= 945 - 40)
    }
}
