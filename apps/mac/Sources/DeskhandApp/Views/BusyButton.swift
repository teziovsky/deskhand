import SwiftUI

/// A button for an action that takes a moment: while `busy`, it is disabled and a small spinner sits over its
/// title (the title keeps its room, so the button does not change size).
struct BusyButton<Label: View>: View {
    let busy: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .opacity(busy ? 0 : 1)
                .overlay {
                    if busy {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel(Text("Working…", bundle: .module))
                    }
                }
        }
        .disabled(busy)
    }
}
