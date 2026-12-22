import SwiftUI
import DeskhandCore

extension KeyCombo {
    /// One cap per key, as macOS orders them: ⌃ ⌥ ⇧ ⌘ then the key.
    var keyCaps: [String] {
        let symbols: [(UInt32, String)] = [
            (Self.control, "⌃"), (Self.option, "⌥"), (Self.shift, "⇧"), (Self.command, "⌘")
        ]
        return symbols.filter { modifiers & $0.0 != 0 }.map(\.1) + [Self.keyName(keyCode)]
    }
}

/// A shortcut drawn as keyboard keys, like a web `<kbd>`.
struct KeyCaps: View {
    let combo: KeyCombo

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(combo.keyCaps.enumerated()), id: \.offset) { _, key in
                KeyCap(label: key)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: combo.displayString))
    }
}

private struct KeyCap: View {
    let label: String

    var body: some View {
        Text(verbatim: label)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.primary)
            .frame(minWidth: 14)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.primary.opacity(0.07))
                    .shadow(color: .black.opacity(0.35), radius: 0, y: 1)
            }
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5))
    }
}
