import AppKit

/// Where presets come from; the app uses `MPDisplayMgr` (MonitorPanel) through the Objective-C runtime.
struct PresetSource {
    var list: (CGDirectDisplayID) -> [String]
    var active: (CGDirectDisplayID) -> String?
    var activate: (CGDirectDisplayID, String) -> Bool
}

/// Apple's display presets ("Apple XDR Display (P3-1600 nits)", "Photography", …).
final class PresetController {
    private let source: PresetSource

    init(source: PresetSource = .live) {
        self.source = source
    }

    func presets(for display: CGDirectDisplayID) -> [String] { source.list(display) }
    func active(for display: CGDirectDisplayID) -> String? { source.active(display) }
    /// True only when the preset is active afterwards.
    func activate(_ name: String, on display: CGDirectDisplayID) -> Bool {
        source.activate(display, name) && source.active(display) == name
    }
}

extension PresetSource {
    static let live = PresetSource(
        list: { id in MonitorPanel.presets(of: id).compactMap { $0.value(forKey: "presetName") as? String } },
        active: { id in
            let preset = MonitorPanel.display(id)?.value(forKey: "activePreset") as? NSObject
            return preset?.value(forKey: "presetName") as? String
        },
        activate: { id, name in
            let selector = NSSelectorFromString("setActivePreset:")
            guard let display = MonitorPanel.display(id), display.responds(to: selector),
                  let preset = MonitorPanel.presets(of: id).first(where: {
                      $0.value(forKey: "presetName") as? String == name
                  }) else { return false }
            _ = display.perform(selector, with: preset)
            return true
        })
}

/// The private MonitorPanel framework, loaded on first use; nil everywhere when it is missing.
private enum MonitorPanel {
    static let manager: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/MonitorPanel.framework/MonitorPanel", RTLD_NOW) != nil,
              let type = NSClassFromString("MPDisplayMgr") as? NSObject.Type else { return nil }
        return type.init()
    }()

    static func display(_ id: CGDirectDisplayID) -> NSObject? {
        (manager?.value(forKey: "displays") as? [NSObject])?.first {
            ($0.value(forKey: "displayID") as? NSNumber)?.uint32Value == id
        }
    }

    static func presets(of id: CGDirectDisplayID) -> [NSObject] {
        guard let display = display(id), display.value(forKey: "hasPresets") as? Bool == true else { return [] }
        return display.value(forKey: "presets") as? [NSObject] ?? []
    }
}
