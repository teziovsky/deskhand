import SwiftUI

/// A problem shown inside the section it belongs to, as System Settings does (no banners).
struct WarningRow<Trailing: View>: View {
    let text: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Label {
                Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension WarningRow where Trailing == EmptyView {
    init(text: String) {
        self.init(text: text) { EmptyView() }
    }
}

extension View {
    /// Buttons that delete or remove something are red; disabled ones are dimmed as usual.
    func destructiveButton() -> some View {
        foregroundStyle(.red)
    }
}
