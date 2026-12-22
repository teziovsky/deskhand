import CoreGraphics
import DeskhandCore

/// Where the switcher panel goes: centred on the chosen screen's visible area (AppKit coordinates).
enum SwitcherPanelPlacement {
    static let margin: CGFloat = 20

    static func frame(
        size: CGSize, showOn: SwitcherSettings.ShowOn, screens: [(id: UInt32, frame: CGRect)], pointer: CGPoint,
        activeWindowScreen: UInt32?
    ) -> CGRect {
        let main = screens.first?.frame ?? CGRect(x: 0, y: 0, width: size.width, height: size.height)
        let screen: CGRect = switch showOn {
        case .pointerScreen: screens.first { $0.frame.contains(pointer) }?.frame ?? main
        case .activeWindowScreen: screens.first { $0.id == activeWindowScreen }?.frame ?? main
        case .mainScreen: main
        }
        let width = min(size.width, screen.width - 2 * margin)
        let height = min(size.height, screen.height - 2 * margin)
        return CGRect(x: screen.midX - width / 2, y: screen.midY - height / 2, width: width, height: height)
    }
}
