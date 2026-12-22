import AppKit
import SwiftUI
import DeskhandCore

/// The Displays section of the menu bar menu (mockup `MenuV2`): a card per display with its brightness capsule
/// and mode, then the settings shared by all displays.
final class DisplayMenu: NSObject {
    private let model: DisplaysPageModel

    init(model: DisplaysPageModel) {
        self.model = model
    }

    func items() -> [NSMenuItem] {
        let displays = model.manager.displays
        guard !displays.isEmpty else { return [] }
        var items: [NSMenuItem] = []
        let sliders = BrightnessSliders()
        for display in displays {
            items.append(hosted(MenuDisplayCard(display: display), title: display.name))
            items.append(brightnessItem(for: display, sliders: sliders))
            if let error = display.brightnessError {
                items.append(hosted(MenuErrorRow(message: error), title: error))
            }
            items.append(modeItem(for: display))
        }
        items.append(.sectionHeader(title: String(localized: "All displays", bundle: .module)))
        if displays.count > 1 {
            let linkTitle = String(localized: "Link brightness", bundle: .module)
            items.append(viewItem(MenuSwitchRowView(
                title: linkTitle, symbol: "link", isOn: model.settings.linkBrightness, onChange: model.setLinked),
                title: linkTitle))
        }
        let strength = MenuCapsuleSlider(
            value: model.settings.blueLight.strength, symbol: "moon.fill", tint: .systemOrange,
            isEnabled: model.settings.blueLight.enabled, onChange: model.setStrength)
        let filterTitle = String(localized: "Blue light filter", bundle: .module)
        items.append(viewItem(MenuSwitchRowView(
            title: filterTitle, symbol: "moon", isOn: model.settings.blueLight.enabled,
            onChange: { [model, strength] on in
                model.setBlueLight(on)
                strength.isEnabled = on
            }), title: filterTitle))
        items.append(viewItem(strength, title: String(localized: "Filter strength", bundle: .module)))
        return items
    }

    private func brightnessItem(for display: ManagedDisplay, sliders: BrightnessSliders) -> NSMenuItem {
        let slider = MenuCapsuleSlider(
            value: display.brightness, symbol: "sun.max.fill", tint: nil,
            isEnabled: display.brightnessUnavailable == nil,
            onChange: { [manager = model.manager] in
                manager.setBrightness($0, for: display)
                // Linked, the other displays moved too: their capsules follow while this one is dragged.
                sliders.follow(except: display)
            })
        sliders.add(slider, for: display)
        return viewItem(slider, title: String(localized: "Brightness", bundle: .module))
    }

    /// The brightness capsules of one menu, so a change of one display shows on the others. The capsules are
    /// held weakly: each one's action holds this, and the menu owns the capsules.
    private final class BrightnessSliders {
        private struct Entry {
            let display: ManagedDisplay
            weak var slider: MenuCapsuleSlider?
        }

        private var entries: [Entry] = []

        func add(_ slider: MenuCapsuleSlider, for display: ManagedDisplay) {
            entries.append(Entry(display: display, slider: slider))
        }

        func follow(except changed: ManagedDisplay) {
            for entry in entries where entry.display !== changed {
                if let slider = entry.slider, slider.value != entry.display.brightness {
                    slider.value = entry.display.brightness
                    // The dragged capsule runs its own event loop: draw now, not when that loop ends.
                    slider.displayIfNeeded()
                }
            }
        }
    }

    private func modeItem(for display: ManagedDisplay) -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: "Mode", bundle: .module), action: nil, keyEquivalent: "")
        item.setSymbol("rectangle.on.rectangle")
        // "Mode" on the left, the current mode on the right in grey (mockup `Main`).
        if let current = display.currentMode {
            let paragraph = NSMutableParagraphStyle()
            paragraph.tabStops = [NSTextTab(textAlignment: .right, location: Self.modeValueTab)]
            let title = NSMutableAttributedString(
                string: item.title + "\t", attributes: [.font: NSFont.menuFont(ofSize: 0), .paragraphStyle: paragraph])
            title.append(NSAttributedString(
                string: DisplayText.menuValue(current, builtIn: display.isBuiltIn),
                attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor,
                             .paragraphStyle: paragraph]))
            item.attributedTitle = title
        }
        let submenu = NSMenu()
        for mode in model.modes(for: display) {
            let modeItem = NSMenuItem(title: DisplayText.modeTitle(mode), action: #selector(pickMode(_:)),
                keyEquivalent: "")
            modeItem.target = self
            modeItem.representedObject = ModeChoice(display: display, mode: mode)
            modeItem.state = mode.id == display.currentModeID ? .on : .off
            submenu.addItem(modeItem)
        }
        submenu.addItem(.separator())
        let showAll = NSMenuItem(
            title: String(localized: "Show all modes", bundle: .module), action: #selector(toggleShowAll(_:)),
            keyEquivalent: "")
        showAll.target = self
        showAll.representedObject = display
        showAll.state = model.showsAll(display) ? .on : .off
        submenu.addItem(showAll)
        item.submenu = submenu
        return item
    }

    /// Where the current mode's right edge sits, measured from the start of the title (after the icon column),
    /// so it ends just before the submenu arrow.
    static let modeValueTab: CGFloat = MenuMetrics.width - 84

    /// A SwiftUI row stretched to the menu's width.
    private func hosted(_ view: some View, title: String) -> NSMenuItem {
        let hosting = NSHostingView(rootView: view.frame(maxWidth: .infinity, alignment: .leading))
        hosting.frame = NSRect(x: 0, y: 0, width: MenuMetrics.width, height: 0)
        hosting.frame.size.height = hosting.fittingSize.height
        // Measured once; from here the menu's width drives the frame.
        hosting.sizingOptions = []
        hosting.autoresizingMask = .width
        return viewItem(hosting, title: title)
    }

    /// A menu item showing a custom view; the title names it for tests and VoiceOver.
    private func viewItem(_ view: NSView, title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.view = view
        view.setAccessibilityLabel(title)
        return item
    }

    private final class ModeChoice: NSObject {
        let display: ManagedDisplay
        let mode: DisplayModeInfo

        init(display: ManagedDisplay, mode: DisplayModeInfo) {
            self.display = display
            self.mode = mode
        }
    }

    @objc private func pickMode(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? ModeChoice else { return }
        model.switchMode(to: choice.mode, on: choice.display)
    }

    @objc private func toggleShowAll(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? ManagedDisplay else { return }
        model.setShowsAll(!model.showsAll(display), for: display)
    }
}

/// A display's card: its icon and name on a lighter rounded background (mockup `MenuV2`).
private struct MenuDisplayCard: View {
    let display: ManagedDisplay

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                .frame(width: MenuRowStyle.iconWidth)
            Text(display.name).fontWeight(.semibold)
            Spacer()
        }
        .padding(.horizontal, MenuRowStyle.textInset - MenuRowStyle.cardInset)
        .frame(height: 26)
        .background(.primary.opacity(0.07), in: .rect(cornerRadius: 7))
        .padding(.horizontal, MenuRowStyle.cardInset)
        .padding(.top, 4)
    }
}

/// Why a display's brightness can't be set, under its capsule.
private struct MenuErrorRow: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .symbolRenderingMode(.multicolor)
            .foregroundStyle(.secondary)
            .padding(.horizontal, MenuRowStyle.textInset)
            .padding(.bottom, 3)
    }
}

/// Insets that line custom rows up with the native items.
enum MenuRowStyle {
    /// The card's edge, in line with the native selection highlight.
    static let cardInset: CGFloat = 5
    /// Where icons start, as in the native items.
    static let textInset: CGFloat = 14
    static let iconWidth: CGFloat = 16
    /// Corner radius of a hovered row's highlight.
    static let highlightRadius: CGFloat = 6
}
