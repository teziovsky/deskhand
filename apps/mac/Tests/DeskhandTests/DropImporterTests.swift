import AppKit
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite struct DropImporterTests {
    private let items = FileManager.default.temporaryDirectory
        .appendingPathComponent("DropImporterTests-\(UUID().uuidString)", isDirectory: true)
    private let pasteboard = NSPasteboard(name: .init("DropImporterTests-\(UUID().uuidString)"))

    private var importer: DropImporter { DropImporter(itemsDirectory: items) }

    private func contents(of directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    @Test func importsFileURLsWithoutCopying() {
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL,
            URL(fileURLWithPath: "/etc/shells") as NSURL])
        let files = importer.files(from: pasteboard)
        #expect(files.map(\.path) == ["/etc/hosts", "/etc/shells"])
        #expect(files.allSatisfy { !$0.appOwned })
        #expect(contents(of: items).isEmpty)
    }

    @Test func importsPlainTextAsFile() throws {
        pasteboard.clearContents()
        pasteboard.setString("Lista zakupów: mleko/chleb\ndruga linia", forType: .string)
        let files = importer.files(from: pasteboard)
        let file = try #require(files.first)
        #expect(file.appOwned)
        #expect(URL(fileURLWithPath: file.path).lastPathComponent == "Lista zakupów- mleko-chleb.txt")
        let text = try String(contentsOfFile: file.path, encoding: .utf8)
        #expect(text == "Lista zakupów: mleko/chleb\ndruga linia")
    }

    @Test func longTextNameIsCut() throws {
        pasteboard.clearContents()
        pasteboard.setString(String(repeating: "a", count: 100), forType: .string)
        let file = try #require(importer.files(from: pasteboard).first)
        #expect(URL(fileURLWithPath: file.path).deletingPathExtension().lastPathComponent.count == 40)
    }

    @Test func blankTextIsNamedText() throws {
        pasteboard.clearContents()
        pasteboard.setString("   \n  ", forType: .string)
        let file = try #require(importer.files(from: pasteboard).first)
        #expect(URL(fileURLWithPath: file.path).lastPathComponent == "Text.txt")
    }

    @Test func importsWebLinkAsWebloc() throws {
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(string: "https://example.com/page")! as NSURL])
        let file = try #require(importer.files(from: pasteboard).first)
        #expect(URL(fileURLWithPath: file.path).lastPathComponent == "example.com.webloc")
        let plist = try #require(NSDictionary(contentsOfFile: file.path))
        #expect(plist["URL"] as? String == "https://example.com/page")
    }

    @Test func importsImageAsPNG() throws {
        pasteboard.clearContents()
        let image = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        pasteboard.writeObjects([image])
        let file = try #require(importer.files(from: pasteboard).first)
        #expect(file.path.hasSuffix("/Image.png"))
        let data = try Data(contentsOf: URL(fileURLWithPath: file.path))
        #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func imageWinsOverItsLink() throws {
        pasteboard.clearContents()
        let image = NSImage(size: NSSize(width: 2, height: 2), flipped: false) { rect in
            NSColor.blue.setFill()
            rect.fill()
            return true
        }
        pasteboard.writeObjects([image])
        pasteboard.setString("https://example.com/cat.png", forType: .URL)
        let file = try #require(importer.files(from: pasteboard).first)
        #expect(file.path.hasSuffix(".png"))
    }

    @Test func uniqueNameOnClash() throws {
        pasteboard.clearContents()
        pasteboard.setString("same", forType: .string)
        let first = try #require(importer.files(from: pasteboard).first)
        let second = try #require(importer.files(from: pasteboard).first)
        #expect(URL(fileURLWithPath: first.path).lastPathComponent == "same.txt")
        #expect(URL(fileURLWithPath: second.path).lastPathComponent == "same 2.txt")
    }

    @Test func emptyPasteboardGivesNothing() {
        pasteboard.clearContents()
        #expect(importer.files(from: pasteboard).isEmpty)
    }

    @Test func pruneDeletesOnlyUnreferencedAppFiles() throws {
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        let kept = items.appendingPathComponent("kept.txt")
        let stale = items.appendingPathComponent("stale.txt")
        let outside = items.deletingLastPathComponent().appendingPathComponent("outside-\(UUID().uuidString).txt")
        for url in [kept, stale, outside] { try Data().write(to: url) }
        importer.pruneUnreferenced(keeping: [kept.path])
        #expect(contents(of: items) == ["kept.txt"])
        #expect(FileManager.default.fileExists(atPath: outside.path))
        try FileManager.default.removeItem(at: outside)
    }
}

extension DropImporterTests {
    @Test func importsJPEGAsJPG() throws {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 3,
            hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        let jpeg = try #require(bitmap?.representation(using: .jpeg, properties: [:]))
        pasteboard.clearContents()
        pasteboard.setData(jpeg, forType: NSPasteboard.PasteboardType("public.jpeg"))
        let file = try #require(importer.files(from: pasteboard).first)
        #expect(file.path.hasSuffix("/Image.jpg"))
        #expect(try Data(contentsOf: URL(fileURLWithPath: file.path)) == jpeg)
    }

    @Test func adoptsAReceivedPromiseFile() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("promise-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        let received = temp.appendingPathComponent("Attachment.pdf")
        try Data("pdf".utf8).write(to: received)
        let file = try #require(importer.adopt(received))
        #expect(file.appOwned)
        #expect(file.path == items.appendingPathComponent("Attachment.pdf").path)
        #expect(!FileManager.default.fileExists(atPath: received.path))
    }

    @Test func dropTargetAcceptsPromisesAndImageData() {
        let accepted = Set(ShelfDropContainer.acceptedTypes.map(\.rawValue))
        #expect(Set(NSFilePromiseReceiver.readableDraggedTypes).isSubset(of: accepted))
        #expect(accepted.contains("public.jpeg"))
        #expect(accepted.contains("public.heic"))
    }
}
