import AppKit
import Observation
import DeskhandCore

/// What the shelf asks Finder and the workspace to do, so tests never open or rename real files.
struct ShelfWorkspace {
    var open: ([URL]) -> Void
    var reveal: ([URL]) -> Void
    /// Renames a file in its folder and returns its new URL.
    var rename: (URL, String) throws -> URL

    static let live = ShelfWorkspace(
        open: { urls in urls.forEach { NSWorkspace.shared.open($0) } },
        reveal: { NSWorkspace.shared.activateFileViewerSelecting($0) },
        rename: { url, name in
            let target = url.deletingLastPathComponent().appendingPathComponent(name)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        })
}

/// The shelf the panel and the settings page show: contents, selection and every user action.
/// Each change is saved at once.
@Observable final class ShelfModel {
    enum RenameError: Error { case invalidName }

    private(set) var contents: ShelfContents
    var selection: Set<UUID> = []
    /// The stack shown open in the panel, if any.
    var expandedStack: UUID?
    /// Ids of files that cannot be found any more.
    private(set) var missing: Set<UUID> = []
    private(set) var saveError: String?
    /// The tile whose name is being edited in place, and the error of the last attempt.
    private(set) var renaming: UUID?
    private(set) var renameError: String?
    /// Batches of entries removed or dragged out this session, newest last (hold the shortcut to restore).
    @ObservationIgnored private var recentlyRemoved: [[ShelfEntry]] = []
    static let maxRemovedBatches = 20
    /// Called after files are added, so the panel can show itself.
    @ObservationIgnored var onAdded: () -> Void = {}
    /// Called after every change of the contents (an edge shelf hides when emptied).
    @ObservationIgnored var onContentsChanged: () -> Void = {}
    /// Grows with every add or combine: tells whether a drag dropped anything.
    @ObservationIgnored private(set) var changeCounter = 0
    @ObservationIgnored let loadOutcome: LoadOutcome

    @ObservationIgnored private var floatingFrames: [String: CGRect]
    @ObservationIgnored private let store: ShelfStore
    @ObservationIgnored private let importer: DropImporter
    @ObservationIgnored private let workspace: ShelfWorkspace

    /// Watches the folders of the shelf's files and the Trash: a deleted file shows as missing at once.
    @ObservationIgnored private lazy var watcher = ShelfFileWatcher { [weak self] in self?.refreshMissing() }

    private func watchFolders() {
        watcher.watch(Set(contents.entries.flatMap(\.files).map {
            URL(fileURLWithPath: $0.path).deletingLastPathComponent().path
        }))
    }

    init(store: ShelfStore, importer: DropImporter, workspace: ShelfWorkspace = .live) {
        self.store = store
        self.importer = importer
        self.workspace = workspace
        let (state, outcome) = store.load()
        contents = state.contents
        floatingFrames = state.floatingFrames
        loadOutcome = outcome
        refreshMissing()
        watchFolders()
        // Only after a good load: an empty shelf from a damaged file must not wipe Shelf Items.
        // Every referenced path is kept, also a Shelf Items file re-added from Finder (appOwned false).
        if outcome == .loaded {
            importer.pruneUnreferenced(keeping: Set(contents.entries.flatMap(\.files).map(\.path)))
        }
    }

    var isEmpty: Bool { contents.entries.isEmpty }

    // MARK: Adding

    /// Adds what was dropped or sent. Promised files (Mail, Photos) arrive a moment later.
    @discardableResult
    func add(from pasteboard: NSPasteboard) -> Bool {
        let files = importer.files(from: pasteboard)
        guard !files.isEmpty else {
            // Read the link now: the drag pasteboard is gone when the promise fails.
            let link = DropImporter.webLink(from: pasteboard)
            return receivePromises(from: pasteboard) { [weak self] files in
                guard let self else { return }
                if files.isEmpty, let link, let file = importer.linkFile(link) { add([file]) } else { add(files) }
            }
        }
        add(files)
        return true
    }

    /// Promised files still on their way (a browser image, a Mail attachment): the shelf shows a spinner.
    private(set) var receiving = 0

    private func add(_ files: [ShelfFile]) {
        guard contents.add(files) != nil else { return }
        changeCounter += 1
        save()
        onAdded()
    }

    func add(urls: [URL]) {
        guard contents.add(urls.map { ShelfFiles.make($0) }) != nil else { return }
        changeCounter += 1
        save()
        onAdded()
    }

    @discardableResult
    func merge(_ entryID: UUID, into targetID: UUID) -> Bool {
        merge([entryID], into: targetID)
    }

    /// Drops dragged tiles onto another tile; the target itself is skipped. False when nothing merged.
    @discardableResult
    func merge(_ entryIDs: [UUID], into targetID: UUID) -> Bool {
        var merged = false
        for id in entryIDs where id != targetID {
            merged = contents.merge(id, into: targetID) || merged
        }
        if merged { save() }
        return merged
    }

    // MARK: Removing

    func split(_ entryID: UUID) {
        contents.split(entryID)
        if expandedStack == entryID { expandedStack = nil }
        save()
    }

    func remove(_ ids: Set<UUID>) {
        recordingRemovals { contents.remove(ids) }
        selection.subtract(ids)
        if let expanded = expandedStack, ids.contains(expanded) { expandedStack = nil }
        save()
    }

    /// The item's X: a tile at the top level, or one file while a stack is open.
    func removeShown(_ id: UUID) {
        if expandedStack != nil { removeFile(id) } else { remove([id]) }
    }

    func removeFile(_ fileID: UUID) {
        recordingRemovals { contents.removeFile(fileID) }
        collapseIfGone()
        save()
    }

    func removeMissing() {
        recordingRemovals { for fileID in missing { contents.removeFile(fileID) } }
        missing = []
        collapseIfGone()
        save()
    }

    func clear() {
        recordingRemovals { contents.clear() }
        selection = selection.filter { contents.entry($0) != nil }
        collapseIfGone()
        save()
    }

    func draggedOut(_ entryID: UUID) {
        contents.draggedOut(entryID)
        collapseIfGone()
        save()
    }

    func draggedOut(file fileID: UUID) {
        contents.draggedOut(file: fileID)
        collapseIfGone()
        save()
    }

    // MARK: Bringing things back

    /// Puts the last removed batch back on top. False when there is nothing to restore.
    @discardableResult
    func restoreLastRemoved() -> Bool {
        // A batch whose items are all back already brings nothing: try the one before it.
        var restored = false
        while !restored, let batch = recentlyRemoved.popLast() {
            restored = contents.restore(batch)
        }
        guard restored else { return false }
        changeCounter += 1
        refreshMissing()
        save()
        return true
    }

    /// Double press of the shortcut: whatever is on the clipboard becomes an item.
    @discardableResult
    func saveClipboard(from pasteboard: NSPasteboard = .general) -> Bool {
        add(from: pasteboard)
    }

    /// Runs a removal and remembers what left the shelf: whole entries, or files taken out of one.
    private func recordingRemovals(_ change: () -> Void) {
        let before = contents.entries
        change()
        var batch: [ShelfEntry] = []
        for old in before {
            guard let now = contents.entry(old.id) else {
                batch.append(old)
                continue
            }
            let gone = old.files.filter { file in !now.files.contains { $0.id == file.id } }
            if !gone.isEmpty { batch.append(ShelfEntry(files: gone, locked: old.locked)) }
        }
        guard !batch.isEmpty else { return }
        recentlyRemoved.append(batch)
        if recentlyRemoved.count > Self.maxRemovedBatches { recentlyRemoved.removeFirst() }
    }

    // MARK: Locks

    func toggleLock(_ entryID: UUID) {
        guard let entry = contents.entry(entryID) else { return }
        contents.setLocked(!entry.locked, entryID)
        save()
    }

    func toggleAllLocks() {
        contents.toggleAllLocks()
        save()
    }

    // MARK: Files

    /// Double-click opens (a stack: all its files); ⌘-double-click reveals in Finder.
    /// Shows the files inside a stack (its count badge, a list row's arrow, or the context menu).
    func expand(_ tile: UUID) {
        guard contents.entry(tile)?.isStack == true else { return }
        expandedStack = tile
        selection = []
    }

    func doubleClicked(_ tile: UUID, reveal: Bool) {
        if reveal { self.reveal([tile]) } else { open([tile]) }
    }

    /// Opens tiles: entries on the shelf, or files while a stack is open.
    func open(_ ids: Set<UUID>) {
        let urls = urls(forTiles: ids)
        if !urls.isEmpty { workspace.open(urls) }
    }

    func reveal(_ ids: Set<UUID>) {
        let urls = urls(forTiles: ids)
        if !urls.isEmpty { workspace.reveal(urls) }
    }

    /// The tiles the panel shows right now: the open stack's files, or the shelf's entries.
    var tileIDs: [UUID] {
        if let expanded = expandedStack.flatMap(contents.entry) { return expanded.files.map(\.id) }
        return contents.entries.map(\.id)
    }

    /// URLs behind tiles, in shelf order. A tile id is an entry id, or a file id inside the open stack.
    func urls(forTiles ids: Set<UUID>) -> [URL] {
        let files = contents.entries.flatMap { entry in
            ids.contains(entry.id) ? entry.files : entry.files.filter { ids.contains($0.id) }
        }
        return files.compactMap(url(for:))
    }

    func removeSelection() {
        let ids = selection
        if expandedStack != nil {
            recordingRemovals { for id in ids { contents.removeFile(id) } }
            selection = []
            collapseIfGone()
            save()
        } else {
            remove(ids)
        }
    }

    /// A drag of tiles out of the shelf ended. A drop somewhere removes them (unless locked).
    func dragEnded(tiles ids: [UUID], operation: NSDragOperation) {
        guard DragOutcome.shouldRemove(operation: operation) else { return }
        recordingRemovals {
            for id in ids {
                if contents.entry(id) != nil {
                    contents.draggedOut(id)
                } else {
                    contents.draggedOut(file: id)
                }
            }
        }
        collapseIfGone()
        save()
    }

    func dragEnded(tile id: UUID, operation: NSDragOperation) {
        dragEnded(tiles: [id], operation: operation)
    }

    /// The URLs of an entry's files that can still be found.
    func urls(for entryID: UUID) -> [URL] {
        contents.entry(entryID)?.files.compactMap(url(for:)) ?? []
    }

    func url(for file: ShelfFile) -> URL? {
        if case .present(let url, _) = ShelfFiles.resolve(file) { return url }
        return nil
    }

    /// A stack gets a new title; a single file is renamed on disk in its folder (the user asked for it).
    func rename(_ entryID: UUID, to name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains(":"),
              let entry = contents.entry(entryID) else { throw RenameError.invalidName }
        if entry.isStack {
            contents.rename(stack: entryID, to: trimmed)
        } else {
            guard let file = entry.files.first, let url = url(for: file) else { throw RenameError.invalidName }
            let renamed = try workspace.rename(url, trimmed)
            let reference = ShelfFiles.make(renamed, appOwned: file.appOwned)
            contents.updatePath(file: file.id, to: renamed.path, bookmark: reference.bookmark)
        }
        save()
    }

    func startRenaming(_ entryID: UUID) {
        renameError = nil
        renaming = entryID
    }

    func cancelRenaming() {
        renaming = nil
        renameError = nil
    }

    /// Applies the in-place rename; on failure the field stays open with the reason.
    func commitRenaming(_ name: String) {
        guard let id = renaming else { return }
        do {
            try rename(id, to: name)
            cancelRenaming()
        } catch RenameError.invalidName {
            renameError = String(localized: "Use a name without “/” or “:”.", bundle: .module)
        } catch {
            renameError = error.localizedDescription
        }
    }

    /// Finds files again (following renames) and marks the ones that are gone.
    func refreshMissing() {
        var gone: Set<UUID> = []
        var changed = false
        for file in contents.entries.flatMap(\.files) {
            switch ShelfFiles.resolve(file) {
            case .missing:
                gone.insert(file.id)
            case .present(_, let refreshed?):
                contents.updatePath(file: file.id, to: refreshed.path, bookmark: refreshed.bookmark)
                changed = true
            case .present:
                break
            }
        }
        if gone != missing { missing = gone }
        if changed { save() }
    }

    // MARK: Panel position

    func floatingFrame(for arrangement: String) -> CGRect? {
        floatingFrames[arrangement]
    }

    func setFloatingFrame(_ frame: CGRect, for arrangement: String) {
        guard floatingFrames[arrangement] != frame else { return }
        floatingFrames[arrangement] = frame
        save()
    }

    // MARK: Private

    private func collapseIfGone() {
        if let expanded = expandedStack, contents.entry(expanded)?.isStack != true { expandedStack = nil }
        let tiles = Set(tileIDs)
        selection = selection.filter { tiles.contains($0) }
    }

    private func save() {
        defer {
            // Files no longer on the shelf are not missing from it.
            let current = Set(contents.entries.flatMap(\.files).map(\.id))
            if !missing.isSubset(of: current) { missing.formIntersection(current) }
            watchFolders()
            onContentsChanged()
        }
        do {
            try store.save(ShelfState(contents: contents, floatingFrames: floatingFrames))
            if saveError != nil { saveError = nil }
        } catch {
            saveError = error.localizedDescription
        }
    }
}

// MARK: Combining and promised files

extension ShelfModel {
    /// Dropping onto an existing tile makes (or grows) a stack.
    @discardableResult
    func combine(from pasteboard: NSPasteboard, into entryID: UUID) -> Bool {
        let files = importer.files(from: pasteboard)
        guard !files.isEmpty else {
            return receivePromises(from: pasteboard) { [weak self] files in
                self?.combine(files, into: entryID)
            }
        }
        combine(files, into: entryID)
        return true
    }

    private func combine(_ files: [ShelfFile], into entryID: UUID) {
        guard !files.isEmpty else { return }
        contents.combine(files, into: entryID)
        changeCounter += 1
        save()
        onAdded()
    }

    private func receivePromises(from pasteboard: NSPasteboard,
                                 then completion: @escaping @MainActor ([ShelfFile]) -> Void) -> Bool {
        let started = importer.receivePromises(from: pasteboard) { [weak self] files in
            self?.receiving -= 1
            completion(files)
        }
        if started { receiving += 1 }
        return started
    }
}
