import AppKit
import Testing
@testable import DeskhandApp

/// Real thumbnails, and image size or video length in the list.
@MainActor @Suite final class ShelfPreviewTests {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("ShelfPreviewTests-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func redPNG(width: Int, height: Int) throws -> URL {
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let url = directory.appendingPathComponent("red-\(width)x\(height).png")
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    @Test func anImageGetsAThumbnailOfItsPicture() async throws {
        let url = try redPNG(width: 120, height: 80)
        let thumbnail = try #require(await ShelfThumbnails.thumbnail(for: url.path, side: 64, scale: 2))
        let rep = try #require(thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil)
            .map(NSBitmapImageRep.init(cgImage:)))
        let centre = try #require(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        #expect(centre.redComponent > 0.9)
        #expect(centre.greenComponent < 0.2)
    }

    @Test func aMissingFileHasNoThumbnail() async {
        #expect(await ShelfThumbnails.thumbnail(for: directory.appendingPathComponent("gone.png").path,
                                                side: 64, scale: 2) == nil)
    }

    @Test func anImagesDetailHasItsSizeInPixels() async throws {
        let url = try redPNG(width: 30, height: 20)
        let detail = await ShelfFileInfo.detail(for: url.path)
        #expect(detail.hasSuffix(" · 30 × 20"))
    }

    @Test func videoLengthReads() {
        #expect(ShelfFileInfo.duration(83) == "1:23")
        #expect(ShelfFileInfo.duration(3725) == "1:02:05")
        #expect(ShelfFileInfo.duration(5) == "0:05")
    }

    /// An image dragged from Safari is a promised file plus its link; the picture is
    /// what the user meant, so the link must not be saved instead of waiting for the promise.
    @Test func aPromisedImageWithALinkIsLeftToThePromise() throws {
        let pasteboard = NSPasteboard(name: .init("ShelfPreviewTests-\(UUID().uuidString)"))
        let promise = try #require(DropImporter.promiseTypes.first)
        pasteboard.declareTypes([promise, .URL], owner: nil)
        pasteboard.setString("https://example.com/photo.jpg", forType: .URL)
        let importer = DropImporter(itemsDirectory: directory)
        #expect(importer.files(from: pasteboard).isEmpty)
        #expect(DropImporter.hasPromises(pasteboard))
    }
}
