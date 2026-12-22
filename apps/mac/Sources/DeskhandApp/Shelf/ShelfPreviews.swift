import AppKit
import AVFoundation
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Real previews of files (a photo, a PDF's first page) instead of their type's icon, as Dropover shows.
/// Folders, apps and anything Quick Look cannot draw keep their Finder icon.
enum ShelfThumbnails {
    private static let cache = NSCache<NSString, NSImage>()
    /// The last preview and icon made for a path, whatever the file's date: what a view shows at once,
    /// without touching the disk, until its task has looked at the file.
    private static let latest = NSCache<NSString, NSImage>()
    private static let icons = NSCache<NSString, NSImage>()

    static func latest(for path: String, side: CGFloat) -> NSImage? {
        latest.object(forKey: "\(path)|\(Int(side))" as NSString)
    }

    static func latestIcon(for path: String) -> NSImage? {
        icons.object(forKey: path as NSString)
    }

    /// The file's Finder icon, or its type's when it is gone. Reads the disk: for a task, not for `body`.
    static func icon(for path: String) -> NSImage {
        let icon = FileManager.default.fileExists(atPath: path)
            ? NSWorkspace.shared.icon(forFile: path) : typeIcon(for: path)
        icons.setObject(icon, forKey: path as NSString)
        return icon
    }

    /// By the name's extension only.
    static func typeIcon(for path: String) -> NSImage {
        NSWorkspace.shared.icon(for: UTType(filenameExtension: URL(fileURLWithPath: path).pathExtension) ?? .data)
    }

    /// nil when the file is gone or has no preview of its own.
    static func thumbnail(for path: String, side: CGFloat, scale: CGFloat) async -> NSImage? {
        let key = key(path, side)
        if let hit = cache.object(forKey: key as NSString) {
            latest.setObject(hit, forKey: "\(path)|\(Int(side))" as NSString)
            return hit
        }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let request = QLThumbnailGenerator.Request(
            fileAt: URL(fileURLWithPath: path), size: CGSize(width: side, height: side), scale: scale,
            representationTypes: .thumbnail)
        guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        else { return nil }
        let image = representation.nsImage
        cache.setObject(image, forKey: key as NSString)
        latest.setObject(image, forKey: "\(path)|\(Int(side))" as NSString)
        return image
    }

    /// The path, size and modification date: an edited file gets a new preview.
    private static func key(_ path: String, _ side: CGFloat) -> String {
        let modified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? 0
        return "\(path)|\(Int(side))|\(modified)"
    }
}

/// The second line of a list row: size, and the picture's pixels or the video's length.
nonisolated enum ShelfFileInfo {
    /// Reads the file (its size, an image's header, a video's length): off the main thread.
    @concurrent static func detail(for path: String, bundle: Bundle = .module) async -> String {
        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentTypeKey])
        else { return "" }
        if values.isDirectory == true, values.contentType?.conforms(to: .package) != true {
            return String(localized: "Folder", bundle: bundle)
        }
        var parts = [values.fileSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }]
        if let type = values.contentType {
            if type.conforms(to: .image) {
                parts.append(pixelSize(of: url))
            } else if type.conforms(to: .audiovisualContent) {
                parts.append(await length(of: url))
            }
        }
        return parts.compactMap(\.self).joined(separator: " · ")
    }

    /// "1:23", "1:02:05".
    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let (hours, minutes, secs) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }

    private static func pixelSize(of url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return "\(width) × \(height)"
    }

    private static func length(of url: URL) async -> String? {
        guard let time = try? await AVURLAsset(url: url).load(.duration), time.isNumeric, time.seconds > 0
        else { return nil }
        return duration(time.seconds)
    }
}
