import SwiftUI
import DeskhandCore

/// Trackpad profiles: three- and four-finger swipes and how far a swipe travels (mockup
/// `SettingsTrackpadGestures`).
extension MouseProfileEditor {
    @ViewBuilder var gestureSections: some View {
        ForEach(SwipeGesture.fingerCounts, id: \.self) { fingers in
            Section(fingers == 3
                ? String(localized: "Three-finger swipes", bundle: .module)
                : String(localized: "Four-finger swipes", bundle: .module)) {
                ForEach(SwipeGesture.Direction.allCases, id: \.self) { direction in
                    GestureRow(
                        gesture: SwipeGesture(fingers: fingers, direction: direction), profile: profile,
                        inheritance: inheritance, systemGestures: systemGestures, switcherShortcuts: switcherShortcuts,
                        test: testGesture, onChange: onChange)
                }
            }
        }
        Section(String(localized: "Feel", bundle: .module)) {
            let distance = profile.swipeDistance ?? inheritance.settings.swipeDistance
            SettingRow(
                title: Text("Swipe distance", bundle: .module),
                caption: caption(own: profile.swipeDistance) { $0.swipeDistance },
                onReset: reset(own: profile.swipeDistance) { $0.swipeDistance = nil }
            ) {
                Text("Short", bundle: .module).font(.caption).foregroundStyle(.secondary)
                Slider(
                    value: Binding(get: { distance }, set: { value in edit { $0.setSwipeDistance(value) } }),
                    in: MouseProfile.swipeDistanceRange)
                    .frame(width: 160)
                Text("Long", bundle: .module).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// One swipe: what it does, the action's details, and a warning when macOS uses the same swipe.
private struct GestureRow: View {
    let gesture: SwipeGesture
    let profile: MouseProfile
    let inheritance: ProfileInheritance
    let systemGestures: SystemGestures
    let switcherShortcuts: [SwitcherShortcutChoice]
    let test: (GestureAction) -> Void
    let onChange: (MouseProfile) -> Void
    /// A kind picked but not stored yet (a shortcut still to record, a switcher shortcut still to pick).
    @State private var pending: GestureChoice?

    private var inherited: ResolvedMouseSettings { inheritance.settings }
    private var action: GestureAction { profile.effectiveGesture(gesture, inherited: inherited) }
    private var choice: GestureChoice { pending ?? GestureChoice(action) }
    private var systemUse: SystemGestures.Use? { systemGestures.systemUse(of: gesture) }

    var body: some View {
        SettingRow(title: title, caption: caption) {
            if choice == .system, let systemUse {
                Text("macOS: \(systemUse.title)", bundle: .module).foregroundStyle(.secondary)
            }
            if choice == .switcher { switcherPicker }
            Picker(selection: Binding(get: { choice }, set: pick)) {
                Text("macOS default", bundle: .module).tag(GestureChoice.system)
                Divider()
                Text("Run shell command", bundle: .module).tag(GestureChoice.shell)
                Text("Press shortcut", bundle: .module).tag(GestureChoice.shortcut)
                if !switcherShortcuts.isEmpty {
                    Text("Show Window Switcher", bundle: .module).tag(GestureChoice.switcher)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()
        }
        if choice == .shell { shellRow }
        if choice == .shortcut { shortcutRow }
        if choice != .system, let systemUse { conflictRow(systemUse) }
    }

    private var title: Text {
        let name = switch gesture.direction {
        case .left: String(localized: "Swipe left", bundle: .module)
        case .right: String(localized: "Swipe right", bundle: .module)
        case .up: String(localized: "Swipe up", bundle: .module)
        case .down: String(localized: "Swipe down", bundle: .module)
        }
        return Text("\(Image(systemName: "arrow.\(gesture.direction.rawValue)"))  \(name)")
    }

    private var caption: String? {
        guard profile.gestures[gesture] == nil, inherited.gestures[gesture] != nil else { return nil }
        return ProfileInheritance.caption(for: inheritance.source { $0.gestures[gesture] })
    }

    private func pick(_ newChoice: GestureChoice) {
        var copy = profile
        copy.setGestureChoice(newChoice, for: gesture, inherited: inherited)
        pending = (newChoice == .shortcut || newChoice == .switcher) && GestureChoice(action) != newChoice
            ? newChoice : nil
        if copy != profile { onChange(copy) }
    }

    private func store(_ newAction: GestureAction) {
        var copy = profile
        copy.setGestureAction(newAction, for: gesture)
        pending = nil
        onChange(copy)
    }

    private var shellRow: some View {
        let command: String = if case .shell(let command) = action { command } else { "" }
        return HStack {
            TextField(
                String(localized: "Command", bundle: .module),
                text: Binding(get: { command }, set: { store(.shell(command: $0)) }),
                prompt: Text(verbatim: "aerospace workspace next"))
                .font(.system(.body, design: .monospaced))
                .labelsHidden()
            Button { test(action) } label: { Text("Test", bundle: .module) }
                .disabled(command.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var shortcutRow: some View {
        let combo: KeyCombo? = if case .shortcut(let combo) = action { combo } else { nil }
        return LabeledContent {
            HStack {
                ShortcutRecorder(combo: Binding(get: { combo }, set: { newCombo in
                    if let newCombo { store(.shortcut(newCombo)) } else { pick(.system) }
                }))
                Button { test(action) } label: { Text("Test", bundle: .module) }
                    .disabled(combo == nil)
            }
        } label: {
            Text("Shortcut", bundle: .module)
        }
    }

    private var switcherPicker: some View {
        let selected: UUID? = if case .switcher(let id) = action { id } else { nil }
        let binding = Binding(get: { selected }, set: { id in id.map { store(.switcher(shortcutID: $0)) } })
        return Picker(selection: binding) {
            if selected == nil { Text("Choose…", bundle: .module).tag(UUID?.none) }
            ForEach(switcherShortcuts) { shortcut in
                Text(shortcut.name).tag(UUID?.some(shortcut.id))
            }
        } label: {
            EmptyView()
        }
        .labelsHidden()
        .fixedSize()
    }

    private func conflictRow(_ use: SystemGestures.Use) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("macOS also uses this swipe for \(use.title)", bundle: .module)
                Text("Both would run. Turn it off in System Settings › Trackpad › More Gestures.", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button { SystemGestures.openTrackpadSettings() } label: { Text("Open…", bundle: .module) }
        }
    }
}

/// A window switcher shortcut a swipe can open (name for the picker, id for the setting).
struct SwitcherShortcutChoice: Identifiable, Hashable {
    let id: UUID
    let name: String
}
