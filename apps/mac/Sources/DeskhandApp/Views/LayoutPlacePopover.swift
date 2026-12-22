import SwiftUI
import DeskhandCore

/// The picked app's place: display, workspace (or not pinned), the workspace drawn with its windows, the
/// ready-made places, percentages, Keep its size and Open if closed.
struct PlacePopover: View {
    let model: LayoutsSettingsModel
    /// Up to this many workspaces the picker is segments (with Not pinned they still fit).
    static let segmentedWorkspaces = 4

    var body: some View {
        if let placement = model.pickedPlacement {
            content(placement)
                .padding(16)
                // At least this wide, and wider when a row needs it: a fixed width cut the content off.
                .frame(minWidth: 468, alignment: .leading)
                .fixedSize()
        }
    }

    private func content(_ placement: Placement) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                LayoutAppIcon(bundleID: placement.bundleID).frame(width: 26, height: 26)
                Text(verbatim: placement.appName).font(.headline)
                Spacer()
                Button(role: .destructive) {
                    model.remove(bundleID: placement.bundleID)
                } label: {
                    Text("Remove", bundle: .module)
                }
                .controlSize(.small)
            }
            let displays = model.matrixDisplays
            if displays.count > 1 {
                labeled(Text("Display", bundle: .module)) {
                    Picker(selection: Binding(
                        get: { placement.display },
                        set: { model.moveApp(placement.bundleID, toDisplay: $0) })
                    ) {
                        ForEach(displays) { Text(verbatim: $0.title).tag($0.display) }
                    } label: {
                        Text("Display", bundle: .module)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            }
            labeled(Text("Workspace", bundle: .module)) { workspacePicker(placement) }
            if placement.workspace == nil {
                Text("Gets this display and place, and stays on whichever workspace it is on.", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Text("Place", bundle: .module).font(.subheadline.weight(.semibold))
            HStack(alignment: .top, spacing: 14) {
                WorkspacePreview(model: model, placement: placement)
                FlowLayout(spacing: 4) {
                    ForEach(ZonePreset.allCases, id: \.self) { preset in
                        PresetButton(preset: preset, selected: preset.zone.isSamePlace(as: placement.zone)) {
                            model.setPickedZone(preset.zone)
                        }
                    }
                }
                .frame(width: 180, alignment: .topLeading)
            }
            if placement.zone != .keep {
                HStack(spacing: 12) {
                    PercentField(title: String(localized: "Left", bundle: .module), model: model, component: \.x)
                    PercentField(title: String(localized: "Top", bundle: .module), model: model, component: \.y)
                    PercentField(
                        title: String(localized: "Width", bundle: .module), model: model, component: \.width)
                    PercentField(
                        title: String(localized: "Height", bundle: .module), model: model, component: \.height)
                }
            }
            switchRow(
                Text("Keep its size", bundle: .module),
                detail: Text("Only its display and workspace; the window keeps its own size", bundle: .module),
                isOn: Binding(get: { placement.zone == .keep }, set: { model.setPickedZone($0 ? .keep : .full) }))
            Divider()
            switchRow(
                Text("Open if closed", bundle: .module), detail: nil,
                isOn: Binding(get: { placement.launch }, set: { model.setLaunch(bundleID: placement.bundleID, $0) }))
        }
    }

    /// Segments while they fit the popover (C1…C4 and Not pinned), a pop-up menu beyond that.
    @ViewBuilder private func workspacePicker(_ placement: Placement) -> some View {
        let names = model.workspaces(on: placement.display)
        let picker = Picker(selection: Binding(get: { placement.workspace }, set: model.setPickedWorkspace)) {
            ForEach(names, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
            if names.count > Self.segmentedWorkspaces { Divider() }
            Text("Not pinned", bundle: .module).tag(String?.none)
        } label: {
            Text("Workspace", bundle: .module)
        }
        .labelsHidden()
        .fixedSize()
        if names.count > Self.segmentedWorkspaces {
            picker.pickerStyle(.menu)
        } else {
            picker.pickerStyle(.segmented)
        }
    }

    private func labeled(_ label: Text, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 10) {
            label.foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
            control()
            Spacer(minLength: 0)
        }
    }

    private func switchRow(_ title: Text, detail: Text?, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                title
                if let detail { detail.font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            Toggle(isOn: isOn) { title }
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }
}

/// The app's workspace with the windows the layout puts there (and the ones not pinned to any): the app's own
/// stands out. Apps in the same place share one window, listed one under the other.
struct WorkspacePreview: View {
    let model: LayoutsSettingsModel
    let placement: Placement

    static func windows(_ placements: [Placement]) -> [[Placement]] {
        var windows: [[Placement]] = []
        for placement in placements {
            if let index = windows.firstIndex(where: { $0.first?.zone.isSamePlace(as: placement.zone) == true }) {
                windows[index].append(placement)
            } else {
                windows.append([placement])
            }
        }
        return windows
    }

    var body: some View {
        let variant = model.variant
        let display = variant.flatMap { $0.displays.indices.contains(placement.display)
            ? $0.displays[placement.display] : nil }
        let here = (variant?.placements ?? []).filter {
            $0.display == placement.display && ($0.workspace == placement.workspace || $0.workspace == nil)
        }
        let aspect = display.map { $0.width / max($0.height, 1) } ?? 16 / 9
        let size = CGSize(width: 200, height: 200 / max(aspect, 0.5))
        VStack(alignment: .leading, spacing: 4) {
            screen(here.filter { $0.zone.unitRect != nil }, size: size)
            let kept = here.filter { $0.zone.unitRect == nil }.map(\.appName)
            if !kept.isEmpty {
                Text("Keep their size: \(kept.joined(separator: ", "))", bundle: .module)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func screen(_ placed: [Placement], size: CGSize) -> some View {
        let inner = CGSize(width: size.width - 8, height: size.height - 8)
        return ZStack(alignment: .topLeading) {
            ForEach(Self.windows(placed), id: \.first?.bundleID) { apps in
                if let rect = apps.first?.zone.unitRect {
                    let mine = apps.contains { $0.bundleID == placement.bundleID }
                    window(apps, mine: mine)
                        .frame(width: max(rect.width * inner.width, 12), height: max(rect.height * inner.height, 10))
                        .offset(x: rect.x * inner.width, y: rect.y * inner.height)
                        .zIndex(mine ? 1 : 0)
                }
            }
        }
        .frame(width: inner.width, height: inner.height, alignment: .topLeading)
        .padding(4)
        .background(.black.opacity(0.35), in: .rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.secondary.opacity(0.5), lineWidth: 1.5))
        .accessibilityHidden(true)
    }

    private func window(_ apps: [Placement], mine: Bool) -> some View {
        VStack(spacing: 1) {
            ForEach(apps, id: \.bundleID) { app in
                Text(verbatim: app.appName)
                    .font(.system(size: 9, weight: app.bundleID == placement.bundleID ? .bold : .medium))
                    .lineLimit(1)
            }
        }
        .padding(2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(mine ? Color.accentColor.opacity(0.5) : Color.secondary.opacity(0.22), in: .rect(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(
            mine ? Color.accentColor : Color.secondary.opacity(0.5), lineWidth: mine ? 1.5 : 1))
        .padding(1)
        .clipped()
    }
}

/// A small display with the preset's place filled in.
private struct PresetButton: View {
    let preset: ZonePreset
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZoneGlyph(zone: preset.zone, selected: selected, size: CGSize(width: 34, height: 22))
                .opacity(selected || hovering ? 1 : 0.75)
                .padding(3)
                .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 5))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(Text(verbatim: LayoutText.preset(preset).capitalizedFirst))
        .accessibilityLabel(Text(verbatim: LayoutText.preset(preset)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One of the four percentages, with a stepper (1 %).
private struct PercentField: View {
    let title: String
    let model: LayoutsSettingsModel
    let component: WritableKeyPath<Zone.UnitRect, Double>

    var body: some View {
        let value = Binding(
            get: { model.pickedPercent(component) ?? 0 }, set: { model.setPickedPercent(component, $0) })
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                TextField(title, value: value, format: .number)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 42)
                Text(verbatim: "%").foregroundStyle(.secondary)
                Stepper(title, value: value, in: 0...100).labelsHidden()
            }
        }
        .disabled(model.pickedPlacement?.zone == .keep)
    }
}
