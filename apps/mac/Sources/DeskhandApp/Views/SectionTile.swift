import SwiftUI

/// A System Settings–style rounded tile with a white symbol, used in the sidebar and page headers.
struct SectionTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(color.gradient)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.55, weight: .medium))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

/// The top of a settings page, as in System Settings: large centered tile, title and a line of description.
/// Used as the first section of a page's `Form`.
struct PageHeader: View {
    let symbol: String
    let color: Color
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            SectionTile(symbol: symbol, color: color, size: 56)
            Text(title).font(.title.bold())
            Text(subtitle)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }
}
