import Foundation

/// Moves a file that could not be decoded aside, so the user can still recover it.
public enum BrokenFileBackup {
    /// Renames `<name>` to `<name>.broken-<timestamp>-<8 hex>` next to it; nil if that fails.
    public static func moveAside(_ url: URL) -> URL? {
        let backup = sibling(of: url, tag: "broken")
        do {
            try FileManager.default.moveItem(at: url, to: backup)
            return backup
        } catch {
            return nil
        }
    }

    /// Copies a file whose invalid values were replaced on reading to `<name>.original-<timestamp>-<8 hex>`,
    /// before the repaired settings are written over it; nil if that fails.
    public static func copyAside(_ url: URL) -> URL? {
        let backup = sibling(of: url, tag: "original")
        do {
            try FileManager.default.copyItem(at: url, to: backup)
            return backup
        } catch {
            return nil
        }
    }

    private static func sibling(of url: URL, tag: String) -> URL {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        return url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).\(tag)-\(stamp)-\(UUID().uuidString.prefix(8))")
    }
}
