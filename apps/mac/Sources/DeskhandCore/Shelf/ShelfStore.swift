import CoreGraphics
import Foundation

/// Everything the shelf keeps between launches.
public struct ShelfState: Codable, Equatable, Sendable {
    public var contents: ShelfContents
    /// The floating panel's frame per display arrangement (`FloatingPlacement.arrangementKey`).
    public var floatingFrames: [String: CGRect]

    public init(contents: ShelfContents = ShelfContents(), floatingFrames: [String: CGRect] = [:]) {
        self.contents = contents
        self.floatingFrames = floatingFrames
    }
}

/// Reads and writes `shelf.json`. Kept apart from `settings.json`, which can be edited by hand.
public final class ShelfStore {
    public static let defaultDirectory: URL = SettingsStore.defaultURL.deletingLastPathComponent()

    public let directory: URL

    public init(directory: URL = ShelfStore.defaultDirectory) {
        self.directory = directory
    }

    public var fileURL: URL { directory.appendingPathComponent("shelf.json") }

    /// Where dropped text, images and links are saved as files.
    public var itemsDirectory: URL { directory.appendingPathComponent("Shelf Items", isDirectory: true) }

    /// A missing file is an empty shelf; a damaged or unreadable one is moved aside and the shelf starts empty.
    public func load() -> (ShelfState, LoadOutcome) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return (ShelfState(), .missingFile) }
        // A file that exists but cannot be read is moved aside too, so the next save cannot overwrite it.
        guard let data = try? Data(contentsOf: fileURL) else {
            return (ShelfState(), .corrupt(backupURL: BrokenFileBackup.moveAside(fileURL)))
        }
        do {
            return (try JSONDecoder().decode(ShelfState.self, from: data), .loaded)
        } catch {
            return (ShelfState(), .corrupt(backupURL: BrokenFileBackup.moveAside(fileURL)))
        }
    }

    public func save(_ state: ShelfState) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}
