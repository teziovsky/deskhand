import AppKit
import DeskhandCore

/// Reads what was dropped (or sent by the Service) and turns it into shelf files. Files are
/// referenced where they are; text, images and web links are saved as new files in `itemsDirectory`.
struct DropImporter {
    let itemsDirectory: URL

    func files(from pasteboard: NSPasteboard) -> [ShelfFile] {
        let fileURLs = pasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !fileURLs.isEmpty { return fileURLs.map { ShelfFiles.make($0) } }
        // An image dragged from a browser also carries its link: the picture is what the user meant.
        if let (data, ext) = Self.imageData(from: pasteboard), let url = save(data, name: "Image", ext: ext) {
            return [ShelfFiles.make(url, appOwned: true)]
        }
        // A promised file (an image dragged from Safari) comes with its link: wait for the file instead.
        if Self.hasPromises(pasteboard) { return [] }
        if let link = Self.webLink(from: pasteboard), let url = saveWebloc(link) {
            return [ShelfFiles.make(url, appOwned: true)]
        }
        if let text = pasteboard.string(forType: .string), !text.isEmpty,
           let url = save(Data(text.utf8), name: Self.name(forText: text), ext: "txt") {
            return [ShelfFiles.make(url, appOwned: true)]
        }
        return []
    }

    /// Deletes files the app created that no shelf entry points at any more. Only looks directly
    /// inside `itemsDirectory`, so a user's file can never be touched.
    func pruneUnreferenced(keeping paths: Set<String>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: itemsDirectory.path)) ?? []
        for name in names {
            let url = itemsDirectory.appendingPathComponent(name)
            guard !paths.contains(url.path) else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func name(forText text: String) -> String {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let cleaned = firstLine.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return cleaned.isEmpty ? "Text" : String(cleaned.prefix(40))
    }

    static let jpeg = NSPasteboard.PasteboardType("public.jpeg")
    static let heic = NSPasteboard.PasteboardType("public.heic")

    /// Image data kept in its own format (PNG, JPEG, HEIC); TIFF becomes PNG.
    private static func imageData(from pasteboard: NSPasteboard) -> (Data, String)? {
        for (type, ext) in [(NSPasteboard.PasteboardType.png, "png"), (jpeg, "jpg"), (heic, "heic")] {
            if let data = pasteboard.data(forType: type) { return (data, ext) }
        }
        guard let tiff = pasteboard.data(forType: .tiff), let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return (png, "png")
    }

    // MARK: File promises (Mail attachments, Photos, browser images)

    static var promiseTypes: [NSPasteboard.PasteboardType] {
        NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    }

    /// How long a source app may take to write its promised files before the shelf goes on without them.
    static let promiseTimeout: TimeInterval = 120

    /// Asks the source app to write its promised files, then moves them into `itemsDirectory`.
    /// Returns false when the pasteboard holds no promises. `completion` runs on the main actor.
    func receivePromises(from pasteboard: NSPasteboard, completion: @escaping @MainActor ([ShelfFile]) -> Void) -> Bool {
        let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil)
            as? [NSFilePromiseReceiver] ?? []
        guard !receivers.isEmpty else { return false }
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("DeskhandShelf-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let collector = PromiseCollector { urls in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let files = urls.compactMap(adopt)
                    try? FileManager.default.removeItem(at: staging)
                    completion(files)
                }
            }
        }
        let queue = OperationQueue()
        var expected = 0
        for receiver in receivers {
            receiver.receivePromisedFiles(atDestination: staging, options: [:], operationQueue: queue) { url, error in
                collector.arrived(error == nil ? url : nil)
            }
            // The names are known only once the files were asked for; a promise holds at least one file.
            expected += max(1, receiver.fileNames.count)
        }
        collector.expect(expected)
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.promiseTimeout) { collector.timeOut() }
        return true
    }

    /// Moves a received file into `itemsDirectory` under a unique name; the app owns it from now on.
    func adopt(_ url: URL) -> ShelfFile? {
        do {
            try FileManager.default.createDirectory(at: itemsDirectory, withIntermediateDirectories: true)
            let target = uniqueURL(name: url.deletingPathExtension().lastPathComponent, ext: url.pathExtension)
            try FileManager.default.moveItem(at: url, to: target)
            return ShelfFiles.make(target, appOwned: true)
        } catch {
            return nil
        }
    }

    static func hasPromises(_ pasteboard: NSPasteboard) -> Bool {
        let types = Set(pasteboard.types ?? [])
        return promiseTypes.contains(where: types.contains)
    }

    /// The web link as a .webloc, when a promised file never came.
    func linkFile(_ link: URL) -> ShelfFile? {
        saveWebloc(link).map { ShelfFiles.make($0, appOwned: true) }
    }

    static func webLink(from pasteboard: NSPasteboard) -> URL? {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []
        return urls.first { $0.scheme == "http" || $0.scheme == "https" }
    }

    private func saveWebloc(_ link: URL) -> URL? {
        let plist: [String: String] = ["URL": link.absoluteString]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else {
            return nil
        }
        return save(data, name: link.host() ?? "Link", ext: "webloc")
    }

    private func save(_ data: Data, name: String, ext: String) -> URL? {
        do {
            try FileManager.default.createDirectory(at: itemsDirectory, withIntermediateDirectories: true)
            let url = uniqueURL(name: name, ext: ext)
            try data.write(to: url, options: .withoutOverwriting)
            return url
        } catch {
            return nil
        }
    }

    private func uniqueURL(name: String, ext: String) -> URL {
        func url(_ base: String) -> URL {
            let plain = itemsDirectory.appendingPathComponent(base)
            return ext.isEmpty ? plain : plain.appendingPathExtension(ext)
        }
        var candidate = url(name)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = url("\(name) \(number)")
            number += 1
        }
        return candidate
    }
}
