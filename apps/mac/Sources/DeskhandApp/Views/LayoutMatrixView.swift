import AppKit
import SwiftUI
import DeskhandCore

/// Column widths the header and the rows share.
private enum MatrixMetrics {
    static let cell: CGFloat = 26
    static let place: CGFloat = 104
    /// With more workspaces than this the place shows only as its drawing, so the names keep their room.
    static let roomyColumns = 12
    static func place(compact: Bool) -> CGFloat { compact ? 36 : place }
    static let open: CGFloat = 42
    static let remove: CGFloat = 24
    static let row: CGFloat = 32
}

/// The layout's apps against its workspaces (mockup C of `layouts-redesign`): a row per app, a column per
/// workspace of every display from the left, and an "Any" column per display for an app not pinned to one.
/// A click in a cell puts the app on that workspace; a click on its own cell (or its place) opens the place.
struct LayoutMatrixView: View {
    let model: LayoutsSettingsModel
    let showRunning: Bool
    let sortByName: Bool

    var body: some View {
        let displays = model.matrixDisplays
        let rows = model.rows(byName: sortByName)
        let compact = displays.map(\.columns.count).reduce(0, +) > MatrixMetrics.roomyColumns
        VStack(spacing: 0) {
            MatrixHeader(model: model, displays: displays, compact: compact)
            Divider()
            if rows.isEmpty {
                Text("No apps yet. Click a cell to add a running app.", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            ForEach(rows, id: \.bundleID) { placement in
                MatrixRow(
                    model: model, bundleID: placement.bundleID, name: placement.appName, placement: placement,
                    displays: displays, compact: compact)
                Divider().opacity(0.6)
            }
            let others = showRunning ? model.otherRunningApps : []
            if !others.isEmpty {
                Text("Running, not in this layout", bundle: .module)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.04))
                ForEach(others) { app in
                    MatrixRow(
                        model: model, bundleID: app.bundleID, name: app.name, placement: nil, displays: displays,
                        compact: compact)
                    Divider().opacity(0.6)
                }
            }
        }
    }
}

private extension View {
    /// The thin line on the left of a display's columns (and of the place column).
    func groupSeparator() -> some View {
        overlay(alignment: .leading) { Rectangle().fill(.separator).frame(width: 1) }
    }
}

/// Display names over their workspace columns. A workspace's name opens Rename / Forget; "+" adds one.
private struct MatrixHeader: View {
    let model: LayoutsSettingsModel
    let displays: [LayoutsSettingsModel.MatrixDisplay]
    let compact: Bool
    @State private var renaming: MatrixColumn?
    @State private var newName = ""

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Text("App", bundle: .module)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
            ForEach(displays) { display in
                VStack(spacing: 4) {
                    HStack(spacing: 2) {
                        Text(verbatim: display.title)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.primary)
                        AddWorkspaceButton(model: model, display: display.display)
                    }
                    .padding(.horizontal, 4)
                    Divider()
                    HStack(spacing: 0) {
                        ForEach(display.columns, id: \.self) { column in
                            workspaceLabel(column).frame(width: MatrixMetrics.cell)
                        }
                    }
                }
                .frame(width: CGFloat(display.columns.count) * MatrixMetrics.cell)
                .groupSeparator()
            }
            Text(compact ? "" : String(localized: "Place", bundle: .module))
                .lineLimit(1)
                .frame(width: MatrixMetrics.place(compact: compact) - 8, alignment: .leading)
                .padding(.leading, 8)
                .groupSeparator()
            Text("Open", bundle: .module)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: MatrixMetrics.open)
                .help(Text("Open if closed", bundle: .module))
            Color.clear.frame(width: MatrixMetrics.remove, height: 1)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.vertical, 6)
        .alert(
            Text("Rename workspace “\(renaming?.workspace ?? "")”", bundle: .module),
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
        ) {
            TextField(String(localized: "New name", bundle: .module), text: $newName)
            Button {
                if let renaming, let name = renaming.workspace {
                    model.renameWorkspace(name, to: newName, on: renaming.display)
                }
                renaming = nil
            } label: {
                Text("Rename", bundle: .module)
            }
            Button(role: .cancel) { renaming = nil } label: { Text("Cancel", bundle: .module) }
        } message: {
            Text("Apps that any layout places on it on this display move to the new name.", bundle: .module)
        }
    }

    @ViewBuilder private func workspaceLabel(_ column: MatrixColumn) -> some View {
        if let name = column.workspace {
            Menu {
                Button {
                    newName = name
                    renaming = column
                } label: {
                    Text("Rename…", bundle: .module)
                }
                Button {
                    model.forgetWorkspace(name, on: column.display)
                } label: {
                    Text("Forget This Workspace", bundle: .module)
                }
                .disabled(!model.canForgetWorkspace(name, on: column.display))
            } label: {
                Text(verbatim: name).font(.caption2.weight(.bold))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        } else {
            Text("Any", bundle: .module)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.tertiary)
                .help(Text("Not pinned: the app gets its display and place, and keeps the workspace it is on",
                           bundle: .module))
        }
    }
}

/// "+" next to a display's name: a workspace name for the display (remembered for this set of displays).
private struct AddWorkspaceButton: View {
    let model: LayoutsSettingsModel
    let display: Int
    @State private var adding = false
    @State private var name = ""

    var body: some View {
        Button {
            adding = true
        } label: {
            Image(systemName: "plus").font(.caption2)
        }
        .buttonStyle(.borderless)
        .help(Text("Add a workspace", bundle: .module))
        .accessibilityLabel(Text("Add a workspace", bundle: .module))
        .popover(isPresented: $adding) {
            HStack {
                TextField(String(localized: "Workspace", bundle: .module), text: $name)
                    .frame(width: 120)
                    .onSubmit(add)
                Button(action: add) { Text("Add", bundle: .module) }
            }
            .padding()
        }
    }

    private func add() {
        model.showWorkspace(name, on: display)
        name = ""
        adding = false
    }
}

/// One app: its cells, its place (the popover), Open if closed and Remove. A running app that is not in the
/// layout has only cells. Focused: ← → move it, Space switches Open if closed, Return opens its place,
/// Delete takes it out.
private struct MatrixRow: View {
    let model: LayoutsSettingsModel
    let bundleID: String
    let name: String
    let placement: Placement?
    let displays: [LayoutsSettingsModel.MatrixDisplay]
    let compact: Bool
    @FocusState private var focused: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                LayoutAppIcon(bundleID: bundleID).frame(width: 20, height: 20)
                Text(verbatim: name).lineLimit(1).truncationMode(.tail)
            }
            .opacity(placement == nil ? 0.6 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 8)
            ForEach(displays) { display in
                HStack(spacing: 0) {
                    ForEach(display.columns, id: \.self) { column in
                        cell(column, on: display).frame(width: MatrixMetrics.cell)
                    }
                }
                .groupSeparator()
            }
            // Fixed boxes: an empty column (a running app's row) keeps its width.
            Color.clear.frame(width: MatrixMetrics.place(compact: compact)).overlay(alignment: .leading) { placeColumn }
                .groupSeparator()
            Color.clear.frame(width: MatrixMetrics.open).overlay { launchColumn }
            Color.clear.frame(width: MatrixMetrics.remove).overlay { removeColumn }
        }
        .frame(height: MatrixMetrics.row)
        .background(background)
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .simultaneousGesture(TapGesture().onEnded { focused = true })
        .onKeyPress(keys: [.leftArrow, .rightArrow, .space, .return, .delete, .deleteForward]) { press in
            handle(press.key)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: name))
    }

    private var background: Color {
        if focused { return Color.accentColor.opacity(0.12) }
        return hovering ? Color.primary.opacity(0.04) : .clear
    }

    private func isOn(_ column: MatrixColumn) -> Bool {
        placement.map { $0.display == column.display && $0.workspace == column.workspace } ?? false
    }

    private func cell(_ column: MatrixColumn, on display: LayoutsSettingsModel.MatrixDisplay) -> some View {
        let on = isOn(column)
        let target = column.workspace ?? String(localized: "\(display.title), any workspace", bundle: .module)
        return MatrixCell(
            isOn: on, zone: placement?.zone,
            help: on
                ? String(localized: "\(name) is on \(target). Click to choose its place.", bundle: .module)
                : String(localized: "Put \(name) on \(target)", bundle: .module)
        ) {
            focused = true
            if on {
                model.pickedApp = bundleID
            } else {
                model.assign(bundleID: bundleID, appName: name, to: column)
            }
        }
    }

    @ViewBuilder private var placeColumn: some View {
        if let placement {
            Button {
                model.pickedApp = bundleID
            } label: {
                HStack(spacing: 6) {
                    ZoneGlyph(zone: placement.zone)
                    if !compact {
                        Text(verbatim: LayoutText.zone(placement.zone).capitalizedFirst)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(Text(verbatim: LayoutText.zone(placement.zone).capitalizedFirst))
            .popover(isPresented: Binding(
                get: { model.pickedApp == bundleID },
                set: { if !$0, model.pickedApp == bundleID { model.pickedApp = nil } }
            ), arrowEdge: .bottom) {
                PlacePopover(model: model)
            }
        }
    }

    @ViewBuilder private var launchColumn: some View {
        if let placement {
            Toggle(isOn: Binding(get: { placement.launch }, set: { model.setLaunch(bundleID: bundleID, $0) })) {
                Text("Open if closed", bundle: .module)
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .help(Text("Open if closed", bundle: .module))
        }
    }

    @ViewBuilder private var removeColumn: some View {
        if placement != nil {
            RemoveButton { model.remove(bundleID: bundleID) }
        }
    }

    private func handle(_ key: KeyEquivalent) -> KeyPress.Result {
        switch key {
        case .leftArrow, .rightArrow:
            if placement != nil {
                model.move(bundleID: bundleID, by: key == .leftArrow ? -1 : 1)
            } else if let first = model.matrixColumns.first {
                model.assign(bundleID: bundleID, appName: name, to: first)
            }
        case .space:
            guard let placement else { return .ignored }
            model.setLaunch(bundleID: bundleID, !placement.launch)
        case .return:
            guard placement != nil else { return .ignored }
            model.pickedApp = bundleID
        case .delete, .deleteForward:
            guard placement != nil else { return .ignored }
            model.remove(bundleID: bundleID)
        default:
            return .ignored
        }
        return .handled
    }
}

/// A cell: a ring to put the app there, or (its own) the app's place drawn small.
private struct MatrixCell: View {
    let isOn: Bool
    let zone: Zone?
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isOn, let zone {
                    ZoneGlyph(zone: zone, selected: true)
                } else {
                    Circle()
                        .fill(Color.accentColor.opacity(hovering ? 0.25 : 0))
                        .overlay(Circle().strokeBorder(
                            hovering ? Color.accentColor : Color.secondary.opacity(0.35), lineWidth: 1.2))
                        .frame(width: 11, height: 11)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isOn ? Color.accentColor.opacity(0.18) : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(Text(verbatim: help))
        .accessibilityLabel(Text(verbatim: help))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct RemoveButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(hovering ? Color.red : Color.secondary.opacity(0.7))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(Text("Remove from this variant", bundle: .module))
        .accessibilityLabel(Text("Remove from this variant", bundle: .module))
    }
}

/// A small display with the place filled in; a dashed box for a window that keeps its size.
struct ZoneGlyph: View {
    let zone: Zone
    var selected = false
    var size = CGSize(width: 18, height: 12)

    var body: some View {
        let color = selected ? Color.accentColor : Color.secondary
        let inner = CGSize(width: size.width - 4, height: size.height - 4)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 2.5).strokeBorder(color, lineWidth: 1.2)
            if let rect = zone.unitRect {
                RoundedRectangle(cornerRadius: 1)
                    .fill(color)
                    .frame(width: max(rect.width * inner.width, 2), height: max(rect.height * inner.height, 2))
                    .offset(x: 2 + rect.x * inner.width, y: 2 + rect.y * inner.height)
            } else {
                RoundedRectangle(cornerRadius: 1)
                    .strokeBorder(color, style: StrokeStyle(lineWidth: 1, dash: [2, 1.5]))
                    .frame(width: size.width * 0.5, height: size.height * 0.5)
                    .offset(x: size.width * 0.25, y: size.height * 0.25)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

extension String {
    /// "left ½" → "Left ½".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
