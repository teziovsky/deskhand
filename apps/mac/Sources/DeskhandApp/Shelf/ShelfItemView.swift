import AppKit
import SwiftUI
import DeskhandCore
import UniformTypeIdentifiers

/// One tile: a file or a stack (fanned icons with a count), with its lock and missing state.
struct ShelfItemView: View {
    let entry: ShelfEntry
    let isMissing: Bool
    let isSelected: Bool
    let isCombineTarget: Bool
    /// Set while the name is being edited in place.
    var renameField: ShelfRenameField?

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                icons.frame(width: 64, height: 64)
            }
            if let renameField {
                renameField
            } else {
                Text(ShelfText.title(for: entry))
                    .font(.caption)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 84)
            }
            if isMissing {
                Text("File missing", bundle: .module).font(.caption2).foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
        .frame(width: ShelfLayout.tileWidth, height: ShelfLayout.tileHeight, alignment: .top)
        .background(isSelected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(isCombineTarget ? 1 : 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var icons: some View {
        ZStack {
            if entry.files.count > 1 {
                ShelfFileIcon(file: entry.files[1]).frame(width: 52, height: 52)
                    .rotationEffect(.degrees(-10)).offset(x: -4)
            }
            if entry.files.count > 2 {
                ShelfFileIcon(file: entry.files[2]).frame(width: 52, height: 52)
                    .rotationEffect(.degrees(7)).offset(x: 4)
            }
            if let first = entry.files.first {
                ShelfFileIcon(file: first).frame(width: 56, height: 56)
            }
        }
        .opacity(isMissing ? 0.4 : 1)
    }
}

/// One item in the list style: icon, name, and its size (or file count for a stack).
struct ShelfListRow: View {
    let entry: ShelfEntry
    @State private var detail = ""
    /// Hovered rows show the lock and X at their end.
    var isHovered = false
    let isMissing: Bool
    let isSelected: Bool
    let isCombineTarget: Bool
    var renameField: ShelfRenameField?

    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    if entry.files.count > 1, let second = entry.files.dropFirst().first {
                        ShelfFileIcon(file: second).frame(width: 28, height: 28).rotationEffect(.degrees(-10))
                            .offset(x: -3)
                    }
                    if let first = entry.files.first { ShelfFileIcon(file: first, side: 32).frame(width: 32,
                        height: 32) }
                }
                .frame(width: 34, height: 34)
                .opacity(isMissing ? 0.4 : 1)
            }
            VStack(alignment: .leading, spacing: 1) {
                if let renameField {
                    renameField
                } else {
                    Text(ShelfText.title(for: entry)).lineLimit(1).truncationMode(.middle)
                }
                if isMissing {
                    Text("File missing", bundle: .module).font(.caption).foregroundStyle(.red)
                } else {
                    Text(entry.isStack ? ShelfText.fileCount(entry.files.count) : detail)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .task(id: entry.files.first?.path) {
                            guard !entry.isStack, let path = entry.files.first?.path else { return }
                            detail = await ShelfFileInfo.detail(for: path)
                        }
                }
            }
            // Room for what shows at the row's end: the stack opener, the lock, the X.
            Spacer(minLength: 8 + (entry.isStack ? 40 : 0) + (entry.locked || isHovered ? 22 : 0)
                + (isHovered ? 22 : 0))
        }
        .padding(.horizontal, 8)
        .frame(height: ShelfLayout.listRowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(isCombineTarget ? 1 : 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Opens a stack to show its files: the count with an arrow, on the tile's icon or at a list row's end.
/// It sits above the tile's mouse layer so it can be clicked.
struct ShelfStackOpenButton: View {
    static let badgeBlue = Color(red: 0.0, green: 0.33, blue: 0.78)
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 2) {
                Text(count, format: .number)
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
            }
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            // A deep blue: white figures stay readable on any shelf tint.
            .background(Self.badgeBlue, in: .capsule)
            .modifier(LargerHitArea())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(Text("Show the files in this stack", bundle: .module))
        .accessibilityLabel(Text("Show the files in this stack", bundle: .module))
    }
}

/// The item buttons are small; a click a few points off still hits them.
struct LargerHitArea: ViewModifier {
    static let margin: CGFloat = 5

    func body(content: Content) -> some View {
        content.padding(Self.margin).contentShape(.rect)
    }
}

/// Takes the item off the shelf (the file itself stays where it is).
struct ShelfRemoveButton: View {
    let remove: () -> Void

    var body: some View {
        Button(action: remove) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 11, height: 11).padding(5)
                .glassEffect(.regular, in: .circle)
                .modifier(LargerHitArea())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(Text("Remove from the shelf", bundle: .module))
        .accessibilityLabel(Text("Remove from the shelf", bundle: .module))
    }
}

/// Finder-style rename in place: ↩ saves, Esc cancels, an error shows under the field.
struct ShelfRenameField: View {
    let model: ShelfModel
    @State var text: String
    var width: CGFloat = 88
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 2) {
            TextField(text: $text) { Text("Name", bundle: .module) }
                .textFieldStyle(.roundedBorder)
                .font(.caption)
                .multilineTextAlignment(width > 88 ? .leading : .center)
                .frame(width: width)
                .focused($focused)
                .onSubmit { model.commitRenaming(text) }
                .onExitCommand { model.cancelRenaming() }
            if let error = model.renameError {
                Text(error).font(.caption2).foregroundStyle(.red).lineLimit(2).frame(width: width)
            }
        }
        .onAppear { focused = true }
    }
}

/// The lock on a tile. It sits above the tile's mouse layer so it can be clicked;
/// ⌥-click locks or unlocks everything.
struct ShelfLockBadge: View {
    /// Unlocked, it shows only on hover, open and dimmed: a click locks.
    let locked: Bool
    let toggle: (_ all: Bool) -> Void

    var body: some View {
        Button {
            toggle(NSEvent.modifierFlags.contains(.option))
        } label: {
            Image(systemName: locked ? "lock.fill" : "lock.open")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(locked ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(width: 11, height: 11)
                .padding(5)
                .glassEffect(.regular, in: .circle)
                .modifier(LargerHitArea())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(locked
            ? Text("Locked: stays on the shelf after dragging out. ⌥-click locks or unlocks all.", bundle: .module)
            : Text("Lock: keep it on the shelf after dragging out. ⌥-click locks all.", bundle: .module))
    }
}

/// A preview of the file when Quick Look has one, else its Finder icon (or its type's when it is gone).
struct ShelfFileIcon: View {
    let file: ShelfFile
    /// The size the preview is made for.
    var side: CGFloat = 64
    @State private var thumbnail: NSImage?
    @Environment(\.displayScale) private var scale
    @Environment(\.shelfShowsPreviews) private var showsPreviews

    @State private var icon: NSImage?
    @Environment(\.shelfMissingFiles) private var missingFiles

    /// `body` runs with every hover and selection change, so it reads nothing from the disk: whether the
    /// file is there comes from the model, the pictures from memory or from the task below.
    var body: some View {
        let isMissing = missingFiles.contains(file.id)
        Group {
            // A file that is gone shows its type's icon, not the preview it had.
            if showsPreviews, !isMissing,
               let thumbnail = thumbnail ?? ShelfThumbnails.latest(for: file.path, side: side) {
                Image(nsImage: thumbnail).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 4))
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
            } else {
                Image(nsImage: shownIcon(isMissing: isMissing)).resizable().scaledToFit()
            }
        }
        .task(id: IconKey(path: file.path, isMissing: isMissing, showsPreviews: showsPreviews)) {
            icon = ShelfThumbnails.icon(for: file.path)
            guard showsPreviews, !isMissing else { return thumbnail = nil }
            thumbnail = await ShelfThumbnails.thumbnail(for: file.path, side: side, scale: scale)
        }
    }

    private func shownIcon(isMissing: Bool) -> NSImage {
        if isMissing { return ShelfThumbnails.typeIcon(for: file.path) }
        return icon ?? ShelfThumbnails.latestIcon(for: file.path) ?? ShelfThumbnails.typeIcon(for: file.path)
    }

    private struct IconKey: Hashable {
        let path: String
        let isMissing: Bool
        let showsPreviews: Bool
    }
}

extension EnvironmentValues {
    /// Settings › Shelf › Show file previews.
    @Entry var shelfShowsPreviews = true
    /// The shelf files that are gone (`ShelfModel.missing`), so an icon need not ask the disk.
    @Entry var shelfMissingFiles: Set<UUID> = []
}
