import Foundation

/// A file the shelf points at. The shelf holds references, not copies.
public struct ShelfFile: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    /// Bookmark data, so a file renamed or moved in Finder is still found.
    public var bookmark: Data
    /// The last known path: shown to the user and used when the bookmark cannot be resolved.
    public var path: String
    /// True for files the app created from dropped text, images or links (in `Shelf Items/`).
    public var appOwned: Bool

    public init(id: UUID = UUID(), bookmark: Data, path: String, appOwned: Bool) {
        self.id = id
        self.bookmark = bookmark
        self.path = path
        self.appOwned = appOwned
    }
}

/// One tile on the shelf: a single file, or a stack of files dropped together.
public struct ShelfEntry: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var files: [ShelfFile]
    /// A locked entry stays on the shelf after it is dragged out.
    public var locked: Bool
    /// A stack's name, set by Rename…; nil shows the first file's name.
    public var title: String?

    public init(id: UUID = UUID(), files: [ShelfFile], locked: Bool = false, title: String? = nil) {
        self.id = id
        self.files = files
        self.locked = locked
        self.title = title
    }

    public var isStack: Bool { files.count > 1 }
}

/// What is on the shelf and every rule about it. Newest entries come first.
public struct ShelfContents: Codable, Equatable, Sendable {
    public private(set) var entries: [ShelfEntry]

    public init(entries: [ShelfEntry] = []) {
        self.entries = entries
    }

    public func entry(_ id: UUID) -> ShelfEntry? {
        entries.first { $0.id == id }
    }

    /// Adds one drop as one entry (a stack when it holds several files). A file already on the
    /// shelf is taken out of its old place first, so it is never listed twice.
    @discardableResult
    public mutating func add(_ files: [ShelfFile]) -> UUID? {
        guard !files.isEmpty else { return nil }
        takeOut(paths: Set(files.map(\.path)))
        let entry = ShelfEntry(files: files)
        entries.insert(entry, at: 0)
        return entry.id
    }

    /// Puts removed entries back at the top, in their order (ids and locks kept). Files that are on
    /// the shelf again meanwhile are taken out of their newer place first.
    /// Returns false when nothing came back (every entry, or every file, is on the shelf again).
    @discardableResult
    public mutating func restore(_ restored: [ShelfEntry]) -> Bool {
        let present = Set(entries.flatMap(\.files).map(\.path))
        let entries = restored.compactMap { old -> ShelfEntry? in
            guard entry(old.id) == nil else { return nil }
            var entry = old
            entry.files.removeAll { present.contains($0.path) }
            return entry.files.isEmpty ? nil : entry
        }
        guard !entries.isEmpty else { return false }
        self.entries.insert(contentsOf: entries, at: 0)
        return true
    }

    /// Drops files onto an existing entry, turning it into (or growing) a stack.
    public mutating func combine(_ files: [ShelfFile], into entryID: UUID) {
        guard entry(entryID) != nil, !files.isEmpty else { return }
        takeOut(paths: Set(files.map(\.path)), sparing: entryID)
        guard let index = index(entryID) else { return }
        let present = Set(entries[index].files.map(\.path))
        entries[index].files += files.filter { !present.contains($0.path) }
    }

    /// Moves every file of one entry into another (dropping a tile onto a tile).
    /// Returns false, changing nothing, when either entry is missing or they are the same.
    @discardableResult
    public mutating func merge(_ entryID: UUID, into targetID: UUID) -> Bool {
        guard entryID != targetID, let source = index(entryID), index(targetID) != nil else { return false }
        let files = entries.remove(at: source).files
        guard let target = index(targetID) else { return false }
        entries[target].files += files
        return true
    }

    /// Turns a stack into one entry per file, in its place, each keeping the stack's lock.
    public mutating func split(_ entryID: UUID) {
        guard let index = index(entryID), entries[index].isStack else { return }
        let stack = entries.remove(at: index)
        let singles = stack.files.map { ShelfEntry(files: [$0], locked: stack.locked) }
        entries.insert(contentsOf: singles, at: index)
    }

    @discardableResult
    public mutating func remove(_ ids: Set<UUID>) -> [ShelfEntry] {
        let removed = entries.filter { ids.contains($0.id) }
        entries.removeAll { ids.contains($0.id) }
        return removed
    }

    /// Removes one file from inside a stack (or a single item).
    public mutating func removeFile(_ fileID: UUID) {
        for index in entries.indices {
            entries[index].files.removeAll { $0.id == fileID }
        }
        entries.removeAll { $0.files.isEmpty }
    }

    /// A successful drag-out of a whole entry: it leaves the shelf unless locked.
    public mutating func draggedOut(_ entryID: UUID) {
        guard let entry = entry(entryID), !entry.locked else { return }
        remove([entryID])
    }

    /// A successful drag-out of one file from an expanded stack.
    public mutating func draggedOut(file fileID: UUID) {
        guard let entry = entries.first(where: { $0.files.contains { $0.id == fileID } }), !entry.locked else {
            return
        }
        removeFile(fileID)
    }

    public mutating func setLocked(_ locked: Bool, _ entryID: UUID) {
        guard let index = index(entryID) else { return }
        entries[index].locked = locked
    }

    /// All locked → unlock all; otherwise lock all (⌥-click on a lock).
    public mutating func toggleAllLocks() {
        let lock = !entries.allSatisfy(\.locked)
        for index in entries.indices { entries[index].locked = lock }
    }

    /// Removes every unlocked entry; locked ones stay, which is what the lock means.
    @discardableResult
    public mutating func clear() -> [ShelfEntry] {
        remove(Set(entries.filter { !$0.locked }.map(\.id)))
    }

    public mutating func rename(stack entryID: UUID, to title: String) {
        guard let index = index(entryID) else { return }
        entries[index].title = title
    }

    public mutating func updatePath(file fileID: UUID, to path: String, bookmark: Data) {
        for entryIndex in entries.indices {
            guard let fileIndex = entries[entryIndex].files.firstIndex(where: { $0.id == fileID }) else { continue }
            entries[entryIndex].files[fileIndex].path = path
            entries[entryIndex].files[fileIndex].bookmark = bookmark
        }
    }

    private func index(_ id: UUID) -> Int? {
        entries.firstIndex { $0.id == id }
    }

    private mutating func takeOut(paths: Set<String>, sparing spared: UUID? = nil) {
        for index in entries.indices where entries[index].id != spared {
            entries[index].files.removeAll { paths.contains($0.path) }
        }
        entries.removeAll { $0.files.isEmpty }
    }
}
