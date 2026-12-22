import AppKit
import DeskhandCore

/// The Layouts module: one hot key per layout, the menu items and the result overlay.
final class LayoutsModule {
    struct Deps {
        var settings: () -> LayoutSettings
        var displays: () -> CurrentDisplays
        /// Nil when the combination cannot be registered.
        var register: (KeyCombo, @escaping () -> Void) -> AnyObject?
        var report: (String, String?) -> Void
    }

    private let deps: Deps
    let executor: LayoutExecutor
    private var hotKeys: [UUID: AnyObject] = [:]
    private(set) var isRunning = false
    /// Layouts whose shortcut did not register (macOS or another app has it).
    private(set) var failed: Set<UUID> = []
    /// A run waits for opened apps; another press meanwhile is ignored.
    private(set) var isArranging = false

    init(deps: Deps, executor: LayoutExecutor) {
        self.deps = deps
        self.executor = executor
    }

    func start() {
        isRunning = true
        applySettings(deps.settings())
    }

    func stop() {
        isRunning = false
        hotKeys = [:]
        failed = []
    }

    /// Re-registers the shortcuts; false when one could not be registered.
    @discardableResult
    func applySettings(_ settings: LayoutSettings) -> Bool {
        hotKeys = [:]
        failed = []
        guard isRunning, settings.enabled else { return true }
        for layout in settings.layouts {
            guard let combo = layout.combo else { continue }
            let id = layout.id
            if let hotKey = deps.register(combo, { [weak self] in self?.arrange(id) }) {
                hotKeys[id] = hotKey
            } else {
                failed.insert(id)
            }
        }
        return failed.isEmpty
    }

    var registeredCount: Int { hotKeys.count }

    /// Menu items: name, shortcut and id, while the module runs.
    var menuLayouts: [WindowLayout] { isRunning ? deps.settings().layouts : [] }

    func arrange(_ id: UUID) {
        Task { await arrangeNow(id) }
    }

    @discardableResult
    func arrangeNow(_ id: UUID) async -> ArrangeReport? {
        guard !isArranging, let layout = deps.settings().layouts.first(where: { $0.id == id }) else { return nil }
        let current = deps.displays()
        guard let match = LayoutMatcher.match(current: current.displays, layout: layout) else {
            deps.report(
                String(localized: "\(layout.name) has no variant for these displays", bundle: .module),
                current.title)
            return nil
        }
        isArranging = true
        defer { isArranging = false }
        let report = await executor.run(layout, match: match, current: current) { [deps] names in
            deps.report(
                String(localized: "Opening \(names.joined(separator: ", "))…", bundle: .module),
                String(localized: "Arranging once they open", bundle: .module))
        }
        let title = String(localized: "Arranged \(layout.name)", bundle: .module)
        let set = match.exact ? current.title : String(
            localized: "\(current.title) (closest: \(CurrentDisplays.title(match.variant.displays)))",
            bundle: .module)
        deps.report(title, ([set] + Self.details(report)).joined(separator: "\n"))
        return report
    }

    static func details(_ report: ArrangeReport) -> [String] {
        var lines: [String] = []
        if !report.launched.isEmpty {
            lines.append(String(
                localized: "Opened: \(report.launched.joined(separator: ", "))", bundle: .module))
        }
        if !report.missing.isEmpty {
            lines.append(String(localized: "Not found: \(report.missing.joined(separator: ", "))", bundle: .module))
        }
        if report.pending > 0 {
            lines.append(String(localized: "\(report.pending) windows get their place when you open their workspace",
                                bundle: .module))
        }
        return lines
    }

    func workspaceChanged() {
        Task {
            // AeroSpace has just put the shown windows back; set the waiting frames after it.
            try? await Task.sleep(for: .milliseconds(120))
            await executor.workspaceChanged()
        }
    }
}

extension LayoutsModule {
    static func live(settings: @escaping () -> LayoutSettings) -> LayoutsModule {
        let hud = ArrangeHUD()
        return LayoutsModule(
            deps: .init(
                settings: settings, displays: { CurrentDisplays.live() },
                register: { combo, action in HotKey(combo: combo, pressed: action) },
                report: { hud.show(title: $0, detail: $1) }),
            executor: LayoutExecutor(deps: .live))
    }
}
