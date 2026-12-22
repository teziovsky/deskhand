import CoreGraphics
import Foundation
import Observation
import ScreenCaptureKit

/// Window previews for the thumbnail view, kept in memory with their capture time. A failed capture keeps
/// the last image (the view shows its age); over the byte limit the least recently used go first.
@Observable
final class ThumbnailCache {
    typealias Capture = ([UInt32], CGSize) async -> [UInt32: CGImage]

    struct Entry {
        let image: CGImage
        let date: Date
    }

    /// Bumped on every change, so views showing images redraw.
    private(set) var version = 0
    @ObservationIgnored private var entries: [UInt32: Entry] = [:]
    @ObservationIgnored private var lastUse: [UInt32: Int] = [:]
    @ObservationIgnored private var useCounter = 0
    @ObservationIgnored private var pending: [UInt32: Task<Void, Never>] = [:]
    @ObservationIgnored private let capture: Capture
    @ObservationIgnored private let byteLimit: Int
    @ObservationIgnored private let debounce: Duration

    init(capture: @escaping Capture = ThumbnailCache.screenCapture, byteLimit: Int = 64 << 20,
         debounce: Duration = .seconds(1)) {
        self.capture = capture
        self.byteLimit = byteLimit
        self.debounce = debounce
    }

    func image(for id: UInt32) -> (image: CGImage, date: Date)? {
        guard let entry = entries[id] else { return nil }
        useCounter += 1
        lastUse[id] = useCounter
        return (entry.image, entry.date)
    }

    /// Captures these windows now (missing or failed ones keep their old image).
    func refresh(ids: [UInt32], size: CGSize) async {
        guard !ids.isEmpty else { return }
        let images = await capture(ids, size)
        let now = Date()
        for (id, image) in images {
            entries[id] = Entry(image: image, date: now)
            useCounter += 1
            lastUse[id] = useCounter
        }
        evict()
        version += 1
    }

    /// A window that just lost focus: capture it once things settle.
    func captureLater(_ id: UInt32, size: CGSize) {
        pending[id]?.cancel()
        pending[id] = Task { [weak self, debounce] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled, let self else { return }
            pending[id] = nil
            await refresh(ids: [id], size: size)
        }
    }

    func clear() {
        pending.values.forEach { $0.cancel() }
        pending = [:]
        entries = [:]
        lastUse = [:]
        version += 1
    }

    private func evict() {
        var bytes = entries.values.reduce(0) { $0 + $1.image.bytesPerRow * $1.image.height }
        let oldestFirst = entries.keys.sorted { lastUse[$0, default: 0] < lastUse[$1, default: 0] }
        for id in oldestFirst where bytes > byteLimit {
            if let entry = entries.removeValue(forKey: id) {
                bytes -= entry.image.bytesPerRow * entry.image.height
                lastUse[id] = nil
            }
        }
    }

    /// ScreenCaptureKit (needs Screen Recording). Windows AeroSpace parked off screen are captured too (spike P3).
    nonisolated static func screenCapture(_ ids: [UInt32], _ size: CGSize) async -> [UInt32: CGImage] {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        else { return [:] }
        let wanted = Set(ids)
        var result: [UInt32: CGImage] = [:]
        for window in content.windows where wanted.contains(window.windowID) {
            let configuration = SCStreamConfiguration()
            let scale = min(size.width / max(window.frame.width, 1), size.height / max(window.frame.height, 1)) * 2
            configuration.width = max(Int(window.frame.width * scale), 1)
            configuration.height = max(Int(window.frame.height * scale), 1)
            configuration.showsCursor = false
            let filter = SCContentFilter(desktopIndependentWindow: window)
            if let image = try? await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: configuration) {
                result[window.windowID] = image
            }
        }
        return result
    }
}
