import AppKit
import SwiftUI
import DeskhandCore

/// Metrics from mockups `SwitcherList` / `SwitcherThumbs`.
enum SwitcherMetrics {
    static let listWidth: CGFloat = 660
    static let rowHeight: CGFloat = 50
    static let maxRows = 12
    static let searchHeight: CGFloat = 44
    static let footerHeight: CGFloat = 30
    static let padding: CGFloat = 10
    static let cardWidth: CGFloat = 220
    static let thumbnailHeight: CGFloat = 132
    static let cardHeight: CGFloat = 132 + 8 + 34 + 16
    static let gridSpacing: CGFloat = 10
    static let maxGridRows = 3

    static func columns(screenWidth: CGFloat) -> Int {
        max(3, min(5, Int((screenWidth - 120) / (cardWidth + 2 * gridSpacing + 16))))
    }

    static func size(view: SwitcherShortcut.View, rows: Int, columns: Int) -> CGSize {
        let chrome = searchHeight + footerHeight + 2 * padding + 8
        switch view {
        case .list:
            return CGSize(width: listWidth, height: chrome + CGFloat(min(max(rows, 1), maxRows)) * (rowHeight + 2))
        case .thumbnails:
            let gridRows = min(max(Int((Double(rows) / Double(columns)).rounded(.up)), 1), maxGridRows)
            let width = CGFloat(columns) * (cardWidth + 16) + CGFloat(columns - 1) * gridSpacing + 2 * padding + 8
            return CGSize(width: width, height: chrome + CGFloat(gridRows) * (cardHeight + gridSpacing))
        }
    }
}

/// App icons by bundle id, looked up once.
@MainActor
final class AppIcons {
    private var icons: [String: NSImage] = [:]

    func icon(for row: SwitcherWindow) -> NSImage {
        if let icon = icons[row.bundleID] { return icon }
        let icon = NSRunningApplication(processIdentifier: row.pid)?.icon
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: row.bundleID)
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSWorkspace.shared.icon(for: .application)
        icons[row.bundleID] = icon
        return icon
    }
}

/// The glass panel's content: search capsule, then the list or the grid, then the key hints.
struct SwitcherPanelView: View {
    let controller: SwitcherController
    let cache: ThumbnailCache
    let icons: AppIcons
    let thumbnailsAllowed: Bool

    private var view: SwitcherShortcut.View { controller.shortcut?.view ?? .list }

    var body: some View {
        VStack(spacing: 8) {
            SearchCapsule(controller: controller)
            ScrollViewReader { proxy in
                ScrollView {
                    if view == .thumbnails {
                        ThumbnailGrid(controller: controller, cache: cache, icons: icons, allowed: thumbnailsAllowed)
                    } else {
                        WindowList(controller: controller, icons: icons)
                    }
                }
                .scrollIndicators(.never)
                .onChange(of: controller.selectedRow?.id) { _, id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id) }
                }
            }
            KeyHints(thumbnails: view == .thumbnails)
        }
        .padding(SwitcherMetrics.padding)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

private struct SearchCapsule: View {
    let controller: SwitcherController
    @FocusState private var fieldFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            if controller.searchFieldActive {
                // A real text field while searching: caret, ⌘A, ⌘C/⌘V/⌘X, ⌘Z, ←→, ⌥⌫ work as anywhere in macOS.
                TextField(
                    String(localized: "Type to search", bundle: .module),
                    text: Binding(get: { controller.query }, set: controller.setSearchText))
                    .textFieldStyle(.plain)
                    .focused($fieldFocused)
                    .onAppear { fieldFocused = true }
            } else {
                // Before the panel has the keyboard (or if it cannot get it) the key tap types here.
                HStack(spacing: 1) {
                    if !controller.query.isEmpty { Text(verbatim: controller.query) }
                    if controller.isSearching { BlinkingCaret() }
                    if controller.query.isEmpty {
                        Text(controller.isSearching ? "Type to search" : "/ to search", bundle: .module)
                            .foregroundStyle(.secondary)
                            .padding(.leading, controller.isSearching ? 3 : 0)
                    }
                }
            }
            Spacer()
            if let name = controller.shortcut?.name {
                Text(verbatim: name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: .capsule)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(.quaternary.opacity(0.6), in: .capsule)
        .padding(.horizontal, 2)
    }
}

/// A text caret blinking like the system's (~0.5 s on, 0.5 s off) while the search takes typing.
private struct BlinkingCaret: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let on = Int(context.date.timeIntervalSinceReferenceDate * 2).isMultiple(of: 2)
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: 2, height: 17)
                .opacity(on ? 1 : 0)
        }
        .accessibilityHidden(true)
    }
}

private struct WindowList: View {
    let controller: SwitcherController
    let icons: AppIcons

    var body: some View {
        // Rows are identified by window id only: an extra `.id(index)` made SwiftUI keep a row's old content
        // when the search changed which window sits at that position.
        VStack(spacing: 2) {
            ForEach(Array(controller.rows.enumerated()), id: \.element.id) { index, row in
                WindowRow(
                    row: row, selected: row.id == controller.selectedRow?.id,
                    showDesktop: controller.shortcut.map { $0.showDesktopNumber || $0.desktops == .all } ?? false,
                    icon: icons.icon(for: row),
                    act: { controller.act($0, row: index) })
                    .contentShape(.rect)
                    .onHover { if $0 { controller.hover(row: index) } }
                    .onTapGesture { controller.click(row: index) }
            }
        }
    }
}

private struct WindowRow: View {
    let row: SwitcherWindow
    let selected: Bool
    let showDesktop: Bool
    let icon: NSImage
    let act: (WindowAction) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: icon).resizable().frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.appName).font(.system(size: 14, weight: .medium))
                Text(verbatim: subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            if row.tabCount > 1 {
                Text("\(row.tabCount) tabs", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
            }
            if selected, !row.isWindowlessApp { actionButtons }
            if let badge = row.badge ?? (showDesktop ? row.desktop : nil) {
                Text(verbatim: badge)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(
                        selected ? AnyShapeStyle(.white.opacity(0.22)) : AnyShapeStyle(.quaternary), in: .capsule)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: SwitcherMetrics.rowHeight)
        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 14))
        .opacity(row.isWindowlessApp && !selected ? 0.55 : 1)
    }

    private var subtitle: String {
        if row.isWindowlessApp { return String(localized: "No open windows", bundle: .module) }
        return row.title.isEmpty ? "—" : row.title
    }

    private var actionButtons: some View {
        HStack(spacing: 4) {
            ActionButton(symbol: "xmark", label: String(localized: "Close window", bundle: .module)) { act(.close) }
            ActionButton(symbol: "minus", label: String(localized: "Minimize window", bundle: .module)) {
                act(.minimize)
            }
            ActionButton(
                symbol: "arrow.up.left.and.arrow.down.right", label: String(localized: "Full screen", bundle: .module)
            ) { act(.fullScreen) }
        }
    }
}

private struct ActionButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 22, height: 22)
                .background(.white.opacity(0.2), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
        .help(Text(verbatim: label))
    }
}

private struct ThumbnailGrid: View {
    let controller: SwitcherController
    let cache: ThumbnailCache
    let icons: AppIcons
    let allowed: Bool

    var body: some View {
        let columns = Array(
            repeating: GridItem(.fixed(SwitcherMetrics.cardWidth + 16), spacing: SwitcherMetrics.gridSpacing),
            count: max(controller.columns, 1))
        LazyVGrid(columns: columns, spacing: SwitcherMetrics.gridSpacing) {
            ForEach(Array(controller.rows.enumerated()), id: \.element.id) { index, row in
                ThumbnailCard(
                    row: row, selected: row.id == controller.selectedRow?.id,
                    showDesktop: controller.shortcut?.showDesktopNumber ?? false,
                    thumbnail: allowed ? cache.image(for: row.id) : nil, version: cache.version,
                    icon: icons.icon(for: row))
                    .contentShape(.rect)
                    .onHover { if $0 { controller.hover(row: index) } }
                    .onTapGesture { controller.click(row: index) }
            }
        }
    }
}

private struct ThumbnailCard: View {
    let row: SwitcherWindow
    let selected: Bool
    let showDesktop: Bool
    let thumbnail: (image: CGImage, date: Date)?
    /// Redraws when the cache changes.
    let version: Int
    let icon: NSImage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                preview
                    .frame(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.thumbnailHeight)
                    .clipShape(.rect(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.1)))
                if showDesktop, let desktop = row.desktop {
                    Text(verbatim: desktop)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(.black.opacity(0.55), in: .capsule)
                        .padding(6)
                }
            }
            .overlay(alignment: .bottomLeading) { age }
            HStack(spacing: 7) {
                Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: row.tabCount > 1
                        ? "\(row.appName) · " + String(localized: "\(row.tabCount) tabs", bundle: .module)
                        : row.appName)
                        .font(.system(size: 12, weight: .semibold))
                    Text(verbatim: row.isWindowlessApp
                        ? String(localized: "No open windows", bundle: .module) : row.title)
                        .font(.system(size: 11))
                        .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                }
                .lineLimit(1)
            }
            .frame(width: SwitcherMetrics.cardWidth, alignment: .leading)
        }
        .padding(8)
        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 16))
        .opacity(row.isWindowlessApp && !selected ? 0.6 : 1)
    }

    @ViewBuilder private var preview: some View {
        if let thumbnail {
            Image(decorative: thumbnail.image, scale: 2).resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.25))
        } else {
            Image(nsImage: icon).resizable().frame(width: 48, height: 48)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary)
        }
    }

    /// "4 min ago" on a preview older than a few seconds (a window nobody looked at since).
    @ViewBuilder private var age: some View {
        if let thumbnail, Date().timeIntervalSince(thumbnail.date) > 30 {
            Label {
                Text(thumbnail.date, format: .relative(presentation: .named))
            } icon: {
                Image(systemName: "clock")
            }
            .font(.system(size: 10))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.black.opacity(0.6), in: .capsule)
            .padding(6)
        }
    }
}

private struct KeyHints: View {
    let thumbnails: Bool

    var body: some View {
        HStack(spacing: 14) {
            hint(thumbnails ? "⇥ ← →" : "⇥", String(localized: "next", bundle: .module))
            hint("↩", String(localized: "switch", bundle: .module))
            hint("esc", String(localized: "cancel", bundle: .module))
            hint("⌘W", String(localized: "close", bundle: .module))
            hint("⌘M", String(localized: "minimize", bundle: .module))
            hint("⌘H", String(localized: "hide", bundle: .module))
            hint("⌘Q", String(localized: "quit", bundle: .module))
            hint("⌘F", String(localized: "full screen", bundle: .module))
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(height: SwitcherMetrics.footerHeight - 8)
    }

    private func hint(_ key: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: key)
                .font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.quaternary, in: .rect(cornerRadius: 4))
            Text(verbatim: text)
        }
    }
}
