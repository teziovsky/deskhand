import SwiftUI

/// General › Updates.
struct UpdatesSection: View {
    let model: UpdatesModel

    var body: some View {
        Section(String(localized: "Updates", bundle: .module)) {
            if model.isSupported {
                Toggle(isOn: Binding(get: { model.checksAutomatically }, set: model.setChecksAutomatically)) {
                    Text("Check for updates automatically", bundle: .module)
                    Text("Once a day. Nothing about you or your Mac is sent.", bundle: .module)
                }
                .toggleStyle(.switch)
                statusRow
            } else {
                Text("This copy was built from source, so it does not update itself.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusRow: some View {
        LabeledContent {
            Button(action: model.checkNow) {
                if model.availableVersion == nil {
                    Text("Check Now", bundle: .module)
                } else {
                    Text("Update…", bundle: .module)
                }
            }
        } label: {
            if let version = model.availableVersion {
                Text("Version \(version) is available", bundle: .module)
            } else if let date = model.lastCheck {
                Text("Last checked: \(Self.format(date))", bundle: .module)
            } else {
                Text("Not checked yet", bundle: .module)
            }
        }
    }

    /// "Today at 14:20".
    static func format(_ date: Date, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }
}
