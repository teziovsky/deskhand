import AppKit
import Foundation
import DeskhandCore

/// The General page's one Accessibility row.
enum AccessibilityStatus: Equatable {
    /// Granted and the scroll tap runs.
    case active
    /// Granted, but the tap could not be started (see `ScrollTapStatus.message`).
    case allowedButNotRunning
    case notAllowed
}

/// What to do with the settings already in a folder the user picks.
enum ExistingSettingsChoice: Equatable {
    /// Take that file's settings (e.g. after a reinstall); the app restarts to apply them everywhere.
    case load
    /// Overwrite it with the current settings.
    case replace
}

@Observable
final class GeneralSettingsModel {
    /// What the General page needs from the rest of the app; the defaults are the real system calls.
    struct Hooks {
        /// Re-applies the current settings to the connected devices and refreshes the Mouse page.
        var reapplyDevices: @MainActor () -> Void = {}
        /// Puts the devices back and stops the scroll tap before the app relaunches.
        var prepareForRelaunch: @MainActor () -> Void = {}
        /// Starts a process that opens the app again once this one has exited; false if it could not start.
        var launchRelauncher: @MainActor () -> Bool = GeneralSettingsModel.launchRelauncher
        var terminate: @MainActor () -> Void = { NSApp.terminate(nil) }
        var isLaunchAtLoginEnabled: @MainActor () -> Bool = { LaunchAtLogin.isEnabled }
        var applyLanguage: @MainActor (AppLanguage) -> Void = { LanguageOverride.apply($0) }
        /// Starts the guided Accessibility onboarding.
        var grantAccessibility: @MainActor () -> Void = {}
        /// Asks for the folder to keep the settings in, starting at the given one; nil when cancelled.
        var pickFolder: @MainActor (URL?) -> URL? = GeneralSettingsModel.pickFolder
        /// Asks before the current settings go into an empty folder although this launch found no settings file.
        var confirmEmptyFolder: @MainActor (URL) -> Bool = GeneralSettingsModel.confirmEmptyFolder
        /// The picked folder already has settings: load them or replace them; nil when cancelled.
        var askAboutExisting: @MainActor (URL) -> ExistingSettingsChoice? = GeneralSettingsModel.askAboutExisting
    }

    @ObservationIgnored let store: SettingsStore
    let permissions: Permissions
    let tapStatus: ScrollTapStatus
    private(set) var launchAtLogin: Bool
    private(set) var launchError: String?
    private(set) var language: AppLanguage
    private(set) var restartNeeded = false
    private(set) var saveError: String?
    /// Inline result of the last Reload when it failed.
    private(set) var reloadError: String?
    /// Shown once after a launch that found the settings file corrupt, or the settings folder unavailable.
    private(set) var launchNotice: String?
    /// The settings file in use (the page shows it).
    private(set) var settingsFileURL: URL
    /// The folder the user picked for the settings; nil for the default file.
    private(set) var customFolder: URL?

    @ObservationIgnored private let mouseBox: MouseSettingsBox
    @ObservationIgnored private let hooks: Hooks
    @ObservationIgnored private let location: SettingsLocation
    @ObservationIgnored private let launchOutcome: LoadOutcome
    private var launchLanguage: AppLanguage

    init(
        store: SettingsStore, mouseBox: MouseSettingsBox, permissions: Permissions, tapStatus: ScrollTapStatus,
        launchOutcome: LoadOutcome = .loaded, location: SettingsLocation = SettingsLocation(defaults: .standard),
        unavailableFolder: URL? = nil, hooks: Hooks = Hooks()
    ) {
        self.store = store
        self.location = location
        self.launchOutcome = launchOutcome
        settingsFileURL = store.fileURL
        customFolder = location.folder
        self.mouseBox = mouseBox
        self.permissions = permissions
        self.tapStatus = tapStatus
        self.hooks = hooks
        launchAtLogin = hooks.isLaunchAtLoginEnabled()
        language = store.settings.general.language
        launchLanguage = store.settings.general.language
        if case .corrupt(let backupURL) = launchOutcome {
            launchNotice = backupURL.map {
                String(localized: """
                    The settings file was invalid, so the defaults are in use. It was kept as \($0.path).
                    """, bundle: .module)
            } ?? String(localized: "The settings file was invalid, so the defaults are in use.", bundle: .module)
        }
        if launchOutcome == .unreadable {
            launchNotice = String(localized: """
                The settings file could not be read, so the defaults are in use. Nothing is saved until Reload \
                reads it.
                """, bundle: .module)
        }
        if case .repaired(let backupURL, let invalid) = launchOutcome {
            launchNotice = Self.repairNotice(invalid: invalid, backupURL: backupURL)
        }
        if let unavailableFolder {
            launchNotice = String(localized: """
                The settings folder \(unavailableFolder.path) is unavailable, so the default settings file is in use \
                until the next launch.
                """, bundle: .module)
        }
        syncLaunchAtLoginWithSystem()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
            launchError = nil
        } catch {
            launchError = error.localizedDescription
        }
        launchAtLogin = hooks.isLaunchAtLoginEnabled()
        saveGeneral { $0.launchAtLogin = launchAtLogin }
    }

    func setLanguage(_ newLanguage: AppLanguage) {
        language = newLanguage
        hooks.applyLanguage(newLanguage)
        restartNeeded = newLanguage != launchLanguage
        saveGeneral { $0.language = newLanguage }
    }

    /// Re-reads the file. A corrupt file is moved aside and the current settings stay in effect
    /// (and are written back, so the file exists again); a missing file is written again too, and one that
    /// cannot be read is left alone. In all three cases nothing is pushed to the devices.
    func reload() {
        let outcome = store.load(onCorrupt: .keepCurrent)
        switch outcome {
        case .corrupt(let backupURL):
            reloadError = backupURL.map {
                String(localized: """
                    The settings file is invalid; the current settings were kept. It was moved to \($0.path).
                    """, bundle: .module)
            } ?? String(localized: "The settings file is invalid; the current settings were kept.", bundle: .module)
            save(store.settings)
            return
        case .missingFile:
            reloadError = String(
                localized: "The settings file was missing; the current settings were written to it again.",
                bundle: .module)
            save(store.settings)
            return
        case .unreadable:
            reloadError = String(
                localized: "The settings file could not be read; the current settings were kept.", bundle: .module)
            return
        case .repaired(let backupURL, let invalid):
            reloadError = Self.repairNotice(invalid: invalid, backupURL: backupURL)
        case .loaded:
            reloadError = nil
        }
        saveError = nil
        launchNotice = nil
        mouseBox.set(store.settings.mouse)
        hooks.reapplyDevices()
        language = store.settings.general.language
        hooks.applyLanguage(language)
        restartNeeded = language != launchLanguage
    }

    /// Which values of the file were invalid (the first few) and where the file as it was is kept.
    static func repairNotice(invalid: [String], backupURL: URL?) -> String {
        let shown = invalid.prefix(4).joined(separator: ", ") + (invalid.count > 4 ? ", …" : "")
        let what = String(
            localized: "Some values in the settings file were invalid and were replaced by defaults: \(shown).",
            bundle: .module)
        guard let backupURL else { return what }
        return what + " " + String(localized: "The file as it was is kept as \(backupURL.path).", bundle: .module)
    }

    /// A write the store had put off (a burst of changes) failed.
    func deferredSaveFailed(_ error: Error) {
        saveError = String(localized: "Could not save the settings: \(error.localizedDescription)", bundle: .module)
    }

    var accessibilityStatus: AccessibilityStatus {
        guard permissions.accessibility else { return .notAllowed }
        return tapStatus.isRunning ? .active : .allowedButNotRunning
    }

    func grantAccessibility() {
        hooks.grantAccessibility()
    }

    /// The system's own first language (ignoring this app's override), for the "System (…)" choice.
    var systemLanguageName: String? {
        let global = CFPreferencesCopyValue(
            "AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost)
        return Self.systemLanguageName(preferredLanguages: global as? [String] ?? [], displayLocale: .current)
    }

    nonisolated static func systemLanguageName(preferredLanguages: [String], displayLocale: Locale) -> String? {
        guard let first = preferredLanguages.first,
              let code = Locale(identifier: first).language.languageCode?.identifier,
              let name = displayLocale.localizedString(forLanguageCode: code)
        else { return nil }
        return name.prefix(1).uppercased(with: displayLocale) + name.dropFirst()
    }

    func dismissLaunchNotice() {
        launchNotice = nil
    }

    func revealSettingsFile() {
        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
    }

    // MARK: Settings location

    /// Change Location…: asks for a folder and moves the settings there.
    func changeLocation() {
        guard let folder = hooks.pickFolder(customFolder ?? SettingsLocation.iCloudDrive) else { return }
        moveSettings(to: folder)
    }

    /// Keeps the settings in `folder`. Settings already there are loaded (then the app restarts) or replaced,
    /// as the user chooses; an empty folder gets the current settings. The previous file stays as it was.
    func moveSettings(to folder: URL) {
        let file = SettingsLocation.file(in: folder)
        guard file.standardizedFileURL != store.fileURL.standardizedFileURL else { return }
        if SettingsLocation.hasSettings(in: folder) {
            switch hooks.askAboutExisting(file) {
            case nil:
                return
            case .replace:
                switchFile(to: file, folder: folder)
            case .load:
                loadAndRestart(file, folder: folder)
            }
        } else {
            // Right after a reinstall iCloud may not have synced yet, so the folder looks empty: ask before
            // writing fresh defaults where the real settings may be on their way.
            if launchOutcome == .missingFile, !hooks.confirmEmptyFolder(folder) { return }
            switchFile(to: file, folder: folder)
        }
    }

    /// Takes the settings in `file` by restarting into them. The file is only read and checked here: the store keeps
    /// its file until exit, so anything saved on the way out can't mix this session's settings into it.
    private func loadAndRestart(_ file: URL, folder: URL) {
        guard SettingsLocation.download(file), let data = try? Data(contentsOf: file) else {
            saveError = String(localized: "The settings file in iCloud could not be downloaded.", bundle: .module)
            return
        }
        guard let loaded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            saveError = String(localized: "The settings file there is invalid; nothing was changed.", bundle: .module)
            return
        }
        location.folder = folder
        customFolder = folder
        settingsFileURL = file
        saveError = nil
        // The language override must be in place before the new process starts.
        hooks.applyLanguage(loaded.general.language)
        restart()
    }

    /// Use Default: back to the file in Application Support, with the current settings.
    func useDefaultLocation() {
        switchFile(to: location.defaultFile, folder: nil)
    }

    /// Writes the current settings to `file` and uses it from now on; on failure nothing changes.
    private func switchFile(to file: URL, folder: URL?) {
        let previous = store.fileURL
        store.relocate(to: file)
        save(store.settings)
        guard saveError == nil else {
            store.relocate(to: previous)
            return
        }
        remember(folder)
    }

    private func remember(_ folder: URL?) {
        location.folder = folder
        customFolder = folder
        settingsFileURL = store.fileURL
        reloadError = nil
    }

    /// The new instance is started only after this one has restored the devices and exited, so it records
    /// the devices' real originals (and the single-instance check does not stop it).
    func restart() {
        guard hooks.launchRelauncher() else { return }
        hooks.prepareForRelaunch()
        hooks.terminate()
    }

    nonisolated static func launchRelauncher() -> Bool {
        let script = """
            i=0
            while kill -0 "$1" 2>/dev/null && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
            exec /usr/bin/open "$2"
            """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier),
            Bundle.main.bundlePath]
        return (try? process.run()) != nil
    }

    static func pickFolder(startingAt folder: URL?) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = String(localized: "Use This Folder", bundle: .module)
        panel.message = String(localized: """
            Pick a folder for the settings file, for example in iCloud Drive, so the settings survive a reinstall.
            """, bundle: .module)
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func confirmEmptyFolder(_ folder: URL) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "No settings in this folder yet", bundle: .module)
        alert.informativeText = String(localized: """
            If you saved settings here before, iCloud may still be syncing them; wait and try again. \
            Otherwise save the current settings here.
            """, bundle: .module)
        alert.addButton(withTitle: String(localized: "Save Here", bundle: .module))
        alert.addButton(withTitle: String(localized: "Cancel", bundle: .module))
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func askAboutExisting(_ file: URL) -> ExistingSettingsChoice? {
        let alert = NSAlert()
        alert.messageText = String(localized: "This folder already has settings", bundle: .module)
        alert.informativeText = String(localized: """
            Load them (the app restarts to apply them) or replace them with the current settings?
            """, bundle: .module)
        alert.addButton(withTitle: String(localized: "Load", bundle: .module))
        alert.addButton(withTitle: String(localized: "Replace", bundle: .module))
        alert.addButton(withTitle: String(localized: "Cancel", bundle: .module))
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .load
        case .alertSecondButtonReturn: return .replace
        default: return nil
        }
    }

    /// The system's Login Items state wins over the file (the user can change it in System Settings).
    private func syncLaunchAtLoginWithSystem() {
        if store.settings.general.launchAtLogin != launchAtLogin {
            saveGeneral { $0.launchAtLogin = launchAtLogin }
        }
    }

    private func saveGeneral(_ change: (inout GeneralSettings) -> Void) {
        var settings = store.settings
        change(&settings.general)
        save(settings)
    }

    private func save(_ settings: AppSettings) {
        do {
            try store.save(settings)
            saveError = nil
        } catch {
            saveError = String(localized: "Could not save the settings: \(error.localizedDescription)", bundle: .module)
        }
    }
}

extension SettingsStoreError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .fileUnreadable:
            String(localized: "the settings file could not be read, so it is not overwritten", bundle: .module)
        }
    }
}
