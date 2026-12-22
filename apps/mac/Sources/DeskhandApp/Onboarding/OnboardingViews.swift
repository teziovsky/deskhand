import AppKit
import SwiftUI

/// "Allow Accessibility": opens by itself while a module that is on needs it.
struct IntroView: View {
    let onboarding: AccessibilityOnboarding

    var body: some View {
        VStack(spacing: 16) {
            AppIconImage(size: 72)
            VStack(spacing: 6) {
                Text("Allow Accessibility", bundle: .module).font(.title2.bold())
                Text("""
                    Deskhand needs it to change scrolling, use the brightness keys, and switch and arrange \
                    windows. macOS asks you to allow this once.
                    """, bundle: .module)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Form {
                LabeledContent {
                    Text("Not allowed yet", bundle: .module).foregroundStyle(.orange)
                } label: {
                    Text("Accessibility", bundle: .module)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(height: 64)
            HStack {
                Button(action: onboarding.later) { Text("Later", bundle: .module).frame(minWidth: 80) }
                    .keyboardShortcut(.cancelAction)
                Button(action: onboarding.grantAccess) { Text("Grant Access…", bundle: .module).frame(minWidth: 120) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 420)
    }
}

/// Floats next to System Settings while the user turns the switch on.
struct HelperView: View {
    let onboarding: AccessibilityOnboarding
    let permissions: Permissions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Turn on “Deskhand”", bundle: .module).font(.headline)
                Text("Flip the switch next to the app. This window closes by itself when it is done.", bundle: .module)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // macOS 26/27 Settings ignore an app dropped on the list, so: "+" and pick it.
            HStack(alignment: .top, spacing: 12) {
                AppIconImage(size: 48)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Not on the list? Click + below the list and choose this app.", bundle: .module)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: Self.showAppInFinder) { Text("Show in Finder", bundle: .module) }
                        .controlSize(.small)
                }
            }
            // A real button across the helper: the main thing to do here.
            Button(action: permissions.openAccessibilitySettings) {
                Text("Open System Settings", bundle: .module).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            HStack {
                ProgressView().controlSize(.small)
                Text("Waiting for permission…", bundle: .module).foregroundStyle(.secondary)
                Spacer()
                Button(action: onboarding.cancel) { Text("Cancel", bundle: .module) }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 320)
        // The helper never activates the app; its buttons still look active.
        .environment(\.controlActiveState, .key)
    }
}

extension HelperView {
    /// Where the app is, for the "+" file picker.
    static func showAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }
}

/// Shown once the permission is granted.
struct AllSetView: View {
    let onboarding: AccessibilityOnboarding

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .green)
            VStack(spacing: 6) {
                Text("You're all set", bundle: .module).font(.title2.bold())
                Text("The modules you turned on are working now.", bundle: .module)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onboarding.openSettings) {
                Text("Open Settings", bundle: .module).frame(minWidth: 160)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(24)
        .frame(width: 380)
    }
}

/// The app's own icon (generic in tests, the real one in the built app).
struct AppIconImage: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage ?? NSImage())
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
