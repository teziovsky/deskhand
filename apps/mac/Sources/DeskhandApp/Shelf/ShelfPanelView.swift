import AppKit
import SwiftUI
import DeskhandCore

/// What the panel looks like right now and how it animates.
@Observable final class ShelfPresentation {
    enum Layout: Equatable {
        case floating
        case edge(ShelfEdge)
    }

    var shown = false
    var layout = Layout.floating
    var animation = FloatingAnimation.springPop
    /// Where "Grow from pointer" grows from, in the glass's unit space.
    var anchor = UnitPoint.center
    var reduceMotion = false
    var itemStyle = ShelfItemStyle.tiles
    // Settings › Shelf.
    var showPreviews = true
    var hoverControls = true
    var undockable = true
}

/// The shelf: system Liquid Glass (`.regular` follows the Clear/Tinted setting), floating or at an edge.
struct ShelfPanelView: View {
    let model: ShelfModel
    let presentation: ShelfPresentation
    let dropState: ShelfDropState
    /// The right-click menu for a tile.
    let menu: (UUID) -> NSMenu?
    /// The docked shelf's header is being pulled (true) or let go (false).
    var undockDrag: (Bool) -> Void = { _ in }

    private var expanded: ShelfEntry? { model.expandedStack.flatMap(model.contents.entry) }

    private var tiles: [ShelfEntry] {
        if let expanded {
            return expanded.files.map { ShelfEntry(id: $0.id, files: [$0], locked: expanded.locked) }
        }
        return model.contents.entries
    }

    private var isList: Bool { presentation.itemStyle == .list }
    @State private var stackAnchor = UnitPoint.center

    var body: some View {
        content
            .glassEffect(.regular, in: shape)
            .overlay {
                shape.strokeBorder(Color.accentColor, lineWidth: 2).opacity(dropState.isTargeted ? 1 : 0)
            }
            .modifier(FloatingEffect(presentation: presentation))
            .padding(outerPadding)
            // The panel never activates the app; its controls still look active, like a menu bar extra.
            .environment(\.controlActiveState, .key)
            .animation(.easeOut(duration: 0.12), value: dropState.isTargeted)
            .environment(\.shelfShowsPreviews, presentation.showPreviews)
            .environment(\.shelfMissingFiles, model.missing)
            .animation(presentation.reduceMotion ? nil : ShelfAnimationCurves.items, value: tiles.map(\.id))
            .animation(ShelfAnimationCurves.stack, value: model.expandedStack)
    }

    @ViewBuilder private var content: some View {
        switch presentation.layout {
        case .floating:
            VStack(spacing: 0) {
                header(compact: false)
                body(columns: ShelfLayout.columns)
                footer(compact: false)
            }
            .frame(width: 320)
        case .edge(.left), .edge(.right):
            VStack(spacing: 0) {
                header(compact: !isList)
                body(columns: 1)
                footer(compact: !isList)
            }
            .frame(width: isList ? ShelfLayout.listSideWidth : ShelfLayout.tileWidth + 40)
        case .edge(.bottom) where isList:
            VStack(spacing: 0) {
                header(compact: false)
                body(columns: 1)
                footer(compact: false)
            }
            .frame(width: 360)
        case .edge(.bottom):
            VStack(spacing: 0) {
                header(compact: false)
                if model.isEmpty {
                    // As large as the row of tiles, so the last item leaving doesn't change the size.
                    emptyState
                        .frame(width: ShelfLayout.rowWidth(forCount: 0), height: ShelfLayout.tileHeight)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                } else {
                    row
                }
                footer(compact: false)
            }
        }
    }

    // MARK: Shape

    /// Rounded on every corner when floating; at an edge only on the corners away from it.
    private var shape: UnevenRoundedRectangle {
        let radius: CGFloat = 26
        let radii = switch presentation.layout {
        case .floating:
            RectangleCornerRadii(topLeading: radius, bottomLeading: radius, bottomTrailing: radius, topTrailing: radius)
        case .edge(.right): RectangleCornerRadii(topLeading: radius, bottomLeading: radius)
        case .edge(.left): RectangleCornerRadii(bottomTrailing: radius, topTrailing: radius)
        case .edge(.bottom): RectangleCornerRadii(topLeading: radius, topTrailing: radius)
        }
        return UnevenRoundedRectangle(cornerRadii: radii, style: .continuous)
    }

    /// Room for the glass's shadow and the pop animation; none on the side touching the screen edge.
    private var outerPadding: EdgeInsets {
        switch presentation.layout {
        case .floating: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)
        case .edge(.right): EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 0)
        case .edge(.left): EdgeInsets(top: 20, leading: 0, bottom: 20, trailing: 20)
        case .edge(.bottom): EdgeInsets(top: 20, leading: 20, bottom: 0, trailing: 20)
        }
    }

    // MARK: Parts

    private func header(compact: Bool) -> some View {
        HStack(spacing: 8) {
            if let expanded {
                // The arrow and the name together take you back.
                Button { model.expandedStack = nil } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left")
                        Text(ShelfText.title(for: expanded)).font(.headline).lineLimit(1)
                        if !compact {
                            Text(ShelfText.fileCount(expanded.files.count)).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help(Text("Back to the shelf", bundle: .module))
                Spacer(minLength: 4)
            } else {
                // The name sits in the middle of the shelf; the grip stays on the left.
                ZStack {
                    HStack(spacing: 6) {
                        Text("Shelf", bundle: .module).font(.headline)
                        if !model.isEmpty, !compact {
                            Text(ShelfText.itemCount(model.contents.entries.count)).foregroundStyle(.secondary)
                        }
                        if model.receiving > 0, !model.isEmpty {
                            ProgressView().controlSize(.mini)
                                .help(Text("Receiving files…", bundle: .module))
                        }
                    }
                    if presentation.layout == .floating {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, compact ? 12 : 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .contentShape(.rect)
        .gesture(WindowDragGesture(), isEnabled: presentation.layout == .floating)
        // Docked: pull the header away from the edge to float it again.
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { _ in undockDrag(true) }
                .onEnded { _ in undockDrag(false) },
            isEnabled: presentation.layout != .floating && expanded == nil && presentation.undockable)
    }

    @ViewBuilder private func body(columns: Int) -> some View {
        if model.isEmpty {
            // Room for three items even when empty, and as tall as the grid or list with items in it.
            emptyState
                .frame(height: isList ? ShelfLayout.listHeight(forCount: 0)
                    : ShelfLayout.gridHeight(forCount: 0, columns: columns))
                .padding(.bottom, isList ? 14 : 16)
                .onAppear { dropState.gridViewport = nil }
        } else {
            // Opening a stack zooms into it: its files grow out of the stack's tile while the shelf zooms
            // past; going back reverses it. Clipped, so nothing leaves the shelf.
            ZStack {
                Group {
                    if isList { list } else { grid(columns: columns) }
                }
                .id(model.expandedStack)
                .transition(stackTransition)
            }
            .clipped()
            .onChange(of: model.expandedStack) { _, new in
                if new != nil { stackAnchor = anchor(of: new) }
            }
        }
    }

    /// Comes alive while a drag is over the shelf; a spinner while promised files arrive.
    private var emptyState: some View {
        VStack(spacing: 8) {
            if model.receiving > 0 {
                ProgressView().controlSize(.regular)
                Text("Receiving files…", bundle: .module).foregroundStyle(.secondary)
            } else {
                Image(systemName: dropState.isTargeted ? "tray.and.arrow.down.fill" : "tray")
                    .font(.largeTitle)
                    .foregroundStyle(
                        dropState.isTargeted ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: dropState.isTargeted)
                Group {
                    if dropState.isTargeted {
                        Text("Release to add", bundle: .module)
                    } else {
                        Text("Drop files here", bundle: .module)
                    }
                }
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func grid(columns: Int) -> some View {
        ScrollView {
            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(ShelfLayout.tileWidth), spacing: ShelfLayout.spacing),
                               count: columns),
                spacing: ShelfLayout.rowSpacing
            ) {
                ForEach(tiles) { tile in self.tile(tile) }
            }
        }
        .thinScrollIndicator()
        .scrollDisabled(!ShelfLayout.scrolls(forCount: tiles.count, columns: columns))
        .frame(height: ShelfLayout.gridHeight(forCount: tiles.count, columns: columns))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dropState.gridViewport = $0 }
        .padding(.horizontal, 12)
        .padding(.bottom, 16)
    }

    /// The list style: one row per item, growing to `maxVisibleListRows`, then scrolling.
    private var list: some View {
        ScrollView {
            LazyVStack(spacing: ShelfLayout.listSpacing) {
                ForEach(tiles) { tile in
                    self.item(tile, row: true)
                }
            }
        }
        .thinScrollIndicator()
        .scrollDisabled(!ShelfLayout.listScrolls(forCount: tiles.count))
        .frame(height: ShelfLayout.listHeight(forCount: tiles.count))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dropState.gridViewport = $0 }
        .padding(.horizontal, 10)
        .padding(.bottom, 14)
    }

    /// The bottom-edge shelf: one row that scrolls sideways.
    private var row: some View {
        ScrollView(.horizontal) {
            LazyHGrid(rows: [GridItem(.fixed(ShelfLayout.tileHeight))], spacing: ShelfLayout.spacing) {
                ForEach(tiles) { tile in self.tile(tile) }
            }
        }
        .thinScrollIndicator(.horizontal)
        .scrollDisabled(tiles.count <= ShelfLayout.maxVisibleInRow)
        .frame(width: ShelfLayout.rowWidth(forCount: tiles.count), height: ShelfLayout.tileHeight)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dropState.gridViewport = $0 }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private func tile(_ tile: ShelfEntry) -> some View {
        item(tile, row: false)
    }

    private func item(_ tile: ShelfEntry, row: Bool) -> some View {
        let isMissing = tile.files.contains { model.missing.contains($0.id) }
        let rename = model.renaming == tile.id
            ? ShelfRenameField(model: model, text: ShelfText.title(for: tile), width: row ? 180 : 88) : nil
        return Group {
            if row {
                ShelfListRow(
                    entry: tile, isHovered: dropState.hoveredTile == tile.id, isMissing: isMissing,
                    isSelected: model.selection.contains(tile.id), isCombineTarget: dropState.combineTarget == tile.id,
                    renameField: rename)
            } else {
                ShelfItemView(
                    entry: tile, isMissing: isMissing, isSelected: model.selection.contains(tile.id),
                    isCombineTarget: dropState.combineTarget == tile.id, renameField: rename)
            }
        }
        .overlay {
            if model.renaming != tile.id {
                ShelfTileInput(tile: tile.id, model: model, dropState: dropState, menu: { menu(tile.id) })
            }
        }
        .overlay(alignment: row ? .trailing : .topLeading) { controls(for: tile, row: row) }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            dropState.tileFrames[tile.id] = $0
        }
        .onDisappear { dropState.tileFrames[tile.id] = nil }
    }

    /// Always laid out, even on an empty shelf: the panel keeps its height when the last item leaves, so it
    /// doesn't jump before it slides away. "Clear Shelf" fades out instead of leaving the layout.
    private func footer(compact: Bool) -> some View {
        HStack(spacing: 8) {
            if !model.missing.isEmpty {
                Button { model.removeMissing() } label: {
                    Label {
                        Text("Remove Missing", bundle: .module)
                    } icon: {
                        Image(systemName: "questionmark.folder")
                    }
                }
                .help(Text("Remove Missing", bundle: .module))
            }
            Spacer(minLength: 0)
            Button { model.clear() } label: {
                Label { Text("Clear Shelf", bundle: .module) } icon: { Image(systemName: "xmark.bin") }
            }
            // Words, not an icon, in every layout.
            .labelStyle(.titleOnly)
            .help(Text("Clear Shelf", bundle: .module))
            .opacity(model.isEmpty ? 0 : 1)
            .disabled(model.isEmpty)
            .accessibilityHidden(model.isEmpty)
        }
        .labelStyle(FooterLabelStyle(compact: compact))
        .buttonStyle(.glass)
        .focusEffectDisabled()
        .controlSize(.small)
        .padding(.horizontal, compact ? 12 : 16)
        .padding(.bottom, 14)
    }
}

// MARK: Item controls and the stack zoom

extension ShelfPanelView {
    /// The shelf's own level zooms a little past; a stack's files zoom out of (and back into) its tile.
    private var stackTransition: AnyTransition {
        if presentation.reduceMotion { return .opacity }
        return model.expandedStack == nil
            ? .scale(scale: 1.08).combined(with: .opacity)
            : .scale(scale: 0.35, anchor: anchor(of: model.expandedStack)).combined(with: .opacity)
    }

    /// Where the stack's tile is in the grid, as the zoom's anchor (remembered for the way back).
    private func anchor(of stack: UUID?) -> UnitPoint {
        guard let stack, let tile = dropState.tileFrames[stack], let viewport = dropState.gridViewport,
              viewport.width > 0, viewport.height > 0
        else { return stackAnchor }
        return UnitPoint(x: (tile.midX - viewport.minX) / viewport.width,
                         y: (tile.midY - viewport.minY) / viewport.height)
    }

    /// On a hovered item: X (remove) and the lock; a locked item keeps its lock; a stack has its opener.
    /// In a list row they line up at its end.
    @ViewBuilder private func controls(for tile: ShelfEntry, row: Bool) -> some View {
        let hovered = dropState.hoveredTile == tile.id && model.renaming != tile.id && presentation.hoverControls
        let topLevel = model.expandedStack == nil
        let lock = topLevel && (tile.locked || hovered)
            ? ShelfLockBadge(locked: tile.locked) { all in all ? model.toggleAllLocks() : model.toggleLock(tile.id) }
            : nil
        let remove = hovered ? ShelfRemoveButton { model.removeShown(tile.id) } : nil
        let opener = topLevel && tile.isStack
            ? ShelfStackOpenButton(count: tile.files.count) { model.expand(tile.id) } : nil
        if row {
            HStack(spacing: 6 - 2 * LargerHitArea.margin) {
                lock
                opener
                remove
            }
            .padding(.trailing, 8 - LargerHitArea.margin)
        } else {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(width: ShelfLayout.tileWidth, height: ShelfLayout.tileHeight).allowsHitTesting(false)
                // Offsets of the visible buttons, less the margin of their larger hit areas.
                remove.offset(x: 4 - LargerHitArea.margin, y: 2 - LargerHitArea.margin)
                opener.offset(x: 60 - LargerHitArea.margin, y: 4 - LargerHitArea.margin)
                lock.offset(x: 64 - LargerHitArea.margin, y: (tile.isStack ? 26 : 2) - LargerHitArea.margin)
            }
        }
    }
}

/// Words in the wide shelves, icons only in the narrow edge column.
private struct FooterLabelStyle: LabelStyle {
    let compact: Bool

    func makeBody(configuration: Configuration) -> some View {
        if compact { configuration.icon } else { configuration.title }
    }
}

/// The panel's entrance and exit (mockup `ShelfAnimations`). An edge shelf slides behind its edge inside
/// its window, which clips it at the screen's edge.
private struct FloatingEffect: ViewModifier {
    let presentation: ShelfPresentation

    func body(content: Content) -> some View {
        let shown = presentation.shown
        let moves = presentation.layout == .floating && !presentation.reduceMotion
        let animation = presentation.animation
        let scale: CGFloat = switch animation {
        case .springPop: shown ? 1 : 0.6
        case .fadeRise: shown ? 1 : 0.98
        case .growFromPointer: shown ? 1 : 0.15
        }
        let edge: ShelfEdge? = if case .edge(let edge) = presentation.layout, !presentation.reduceMotion {
            edge
        } else {
            nil
        }
        content
            .visualEffect { content, proxy in
                // Past the glass and its 20 pt margin: fully behind the edge.
                let width = proxy.size.width + 24, height = proxy.size.height + 24
                let away: CGSize = switch edge {
                case .left: CGSize(width: -width, height: 0)
                case .right: CGSize(width: width, height: 0)
                case .bottom: CGSize(width: 0, height: height)
                case nil: .zero
                }
                return content.offset(shown ? .zero : away)
            }
            .scaleEffect(moves ? scale : 1, anchor: animation == .growFromPointer ? presentation.anchor : .center)
            .offset(y: moves && animation == .fadeRise && !shown ? 28 : 0)
            .opacity(presentation.layout == .floating || presentation.reduceMotion ? (shown ? 1 : 0) : 1)
    }
}
