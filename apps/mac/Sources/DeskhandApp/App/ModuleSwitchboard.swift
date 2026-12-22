import DeskhandCore

/// Starts and stops whole modules to match their on/off switches. Calls a module's `start` or `stop`
/// only when its state changes, so `apply` can run after every settings change.
final class ModuleSwitchboard {
    struct Module {
        let start: () -> Void
        let stop: () -> Void
    }

    private var modules: [AppModule: Module]
    private var running: Set<AppModule> = []

    init(modules: [AppModule: Module] = [:]) {
        self.modules = modules
    }

    /// Adds a module built after the switchboard (it starts on the next `apply`).
    func register(_ module: AppModule, _ lifecycle: Module) {
        modules[module] = lifecycle
    }

    /// Modules that exist in this build, in sidebar order.
    var available: [AppModule] {
        AppModule.allCases.filter { modules[$0] != nil }
    }

    func isRunning(_ module: AppModule) -> Bool {
        running.contains(module)
    }

    func apply(_ settings: AppSettings) {
        for module in AppModule.allCases {
            guard let lifecycle = modules[module] else { continue }
            let wanted = settings.isEnabled(module)
            if wanted, !running.contains(module) {
                running.insert(module)
                lifecycle.start()
            } else if !wanted, running.contains(module) {
                running.remove(module)
                lifecycle.stop()
            }
        }
    }

    func stopAll() {
        for module in AppModule.allCases where running.contains(module) {
            running.remove(module)
            modules[module]?.stop()
        }
    }
}
