import AppKit

/// The "Add Selected Files to Shelf" Service (Finder › Services; the user can bind a shortcut to it
/// in Keyboard Shortcuts). Declared in Info.plist under `NSServices`.
final class ShelfServiceProvider: NSObject {
    private let model: ShelfModel
    private let isEnabled: () -> Bool
    private let added: () -> Void

    /// - Parameters:
    ///   - isEnabled: the Shelf module's switch; macOS keeps listing the Service when it is off.
    ///   - added: files were added (the focus goes back to the app the Service was used in).
    init(model: ShelfModel, isEnabled: @escaping () -> Bool = { true }, added: @escaping () -> Void = {}) {
        self.model = model
        self.isEnabled = isEnabled
        self.added = added
    }

    /// Adds the selected files as one entry (a stack for several); the shelf shows itself without taking
    /// the focus.
    @objc func addFilesToShelf(
        _ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard isEnabled() else {
            error.pointee = String(localized: "The shelf is switched off.", bundle: .module) as NSString
            return
        }
        guard model.add(from: pboard) else {
            error.pointee = String(localized: "Nothing to add to the shelf.", bundle: .module) as NSString
            return
        }
        added()
    }
}
