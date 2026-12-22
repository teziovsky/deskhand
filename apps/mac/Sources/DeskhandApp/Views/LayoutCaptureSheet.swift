import SwiftUI
import DeskhandCore

/// "Capture current windows" (mockup C): what was found, with switches, then Save Variant.
struct LayoutCaptureSheet: View {
    @Bindable var model: LayoutsSettingsModel

    var body: some View {
        if let capture = model.capture {
            VStack(alignment: .leading, spacing: 12) {
                Text("Capture for \(capture.current.title)", bundle: .module).font(.title3.bold())
                Text("""
                    Found \(capture.windows.count) apps with windows. Keep the ones this layout should place. \
                    Windows on other workspaces keep their size and only get their workspace back.
                    """, bundle: .module)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                CaptureDesk(capture: capture)
                List {
                    ForEach(capture.windows) { window in
                        Toggle(isOn: Binding(
                            get: { model.capture?.include.contains(window.bundleID) ?? false },
                            set: { on in
                                if on {
                                    model.capture?.include.insert(window.bundleID)
                                } else {
                                    model.capture?.include.remove(window.bundleID)
                                }
                            })) {
                            HStack(spacing: 8) {
                                LayoutAppIcon(bundleID: window.bundleID).frame(width: 20, height: 20)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: window.appName)
                                    Text(verbatim: whereText(window, capture: capture))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .toggleStyle(.switch)
                    }
                }
                .frame(minHeight: 200)
                Toggle(isOn: Binding(get: { model.capture?.snap ?? true }, set: { model.capture?.snap = $0 })) {
                    Text("Round sizes to full screen / halves", bundle: .module)
                }
                .toggleStyle(.switch)
                HStack {
                    Button(role: .cancel) { model.capture = nil } label: { Text("Cancel", bundle: .module) }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button { model.saveCapture() } label: { Text("Save Variant", bundle: .module) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(capture.include.isEmpty)
                }
            }
            .padding(20)
            .frame(width: 560, height: 640)
        }
    }

    private func whereText(_ window: CapturedWindow, capture: LayoutsSettingsModel.Capture) -> String {
        let placement = LayoutCapturer.variant(
            from: [window], current: capture.current, snap: capture.snap, include: [window.bundleID]
        ).placements.first
        let variant = LayoutVariant(displays: capture.current.displays)
        let text = placement.map { LayoutText.where($0, in: variant) } ?? ""
        return window.visible ? text : text + " " + String(localized: "(other workspace)", bundle: .module)
    }
}

/// The displays with the visible windows drawn where they are.
private struct CaptureDesk: View {
    let capture: LayoutsSettingsModel.Capture

    var body: some View {
        let frames = capture.current.frames
        let union = frames.reduce(CGRect.null) { $0.union($1) }
        let scale = min(520 / max(union.width, 1), 150 / max(union.height, 1))
        ZStack(alignment: .topLeading) {
            ForEach(frames.indices, id: \.self) { index in
                let frame = frames[index]
                RoundedRectangle(cornerRadius: 6)
                    .fill(.black.opacity(0.35))
                    .strokeBorder(.secondary.opacity(0.5), lineWidth: 2)
                    .frame(width: frame.width * scale, height: frame.height * scale)
                    .offset(x: (frame.minX - union.minX) * scale, y: (union.maxY - frame.maxY) * scale)
            }
            ForEach(capture.windows.filter(\.visible).reversed()) { window in
                if let frame = window.frame?.intersection(union), !frame.isNull {
                    let on = capture.include.contains(window.bundleID)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.accentColor.opacity(on ? 0.55 : 0.12))
                        .strokeBorder(.white.opacity(0.35))
                        .overlay(alignment: .topLeading) {
                            Text(verbatim: window.appName).font(.system(size: 9, weight: .semibold))
                                .padding(3).lineLimit(1)
                        }
                        .frame(width: frame.width * scale, height: frame.height * scale)
                        .offset(x: (frame.minX - union.minX) * scale, y: (union.maxY - frame.maxY) * scale)
                }
            }
        }
        .frame(width: union.width * scale, height: union.height * scale, alignment: .topLeading)
        .frame(maxWidth: .infinity)
    }
}
