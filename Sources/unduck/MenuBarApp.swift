import AppKit
import DuckingCore
import Observation
import SwiftUI

@MainActor @Observable
final class MenuModel {
    private(set) var presentation = MenuPresentation(ControllerSnapshot())
    private(set) var loginMenu: LoginItemMenu
    private let engine: Engine
    private let loginItem: LoginItemController
    private var timers: [Timer] = []

    init(engine: Engine, loginItem: LoginItemController) {
        self.engine = engine
        self.loginItem = loginItem
        loginMenu = loginItem.menu
        timers = [
            Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            },
            // Approval happens in System Settings, outside the app; slower, as the status is an XPC call.
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshLoginItem() }
            },
        ]
    }

    var launchAtLogin: Bool {
        get { loginMenu.isOn }
        set { loginItem.set(newValue); refreshLoginItem() }
    }

    func refreshLoginItem() { loginMenu = loginItem.menu }

    var enabled: Bool {
        get { engine.enabled }
        set { engine.enabled = newValue; refresh() }
    }

    func refresh() { presentation = MenuPresentation(engine.snapshot) }

    var symbolName: String {
        switch presentation.symbol {
        case .off: "speaker.slash"
        case .waiting: "speaker.wave.1"
        case .compensating: "speaker.wave.3.fill"
        case .error: "exclamationmark.triangle"
        }
    }
}

struct UnduckApp: App {
    @State private var model: MenuModel

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let engine = Engine()
        engine.start()
        AppLifetime.keep(engine)
        let loginItem = LoginItemController(service: MainAppLoginService(), isAppBundle: MainAppLoginService.runsFromAppBundle)
        _model = State(initialValue: MenuModel(engine: engine, loginItem: loginItem))
    }

    var body: some Scene {
        MenuBarExtra {
            Text(verbatim: model.presentation.headline)
            ForEach(model.presentation.deviceLines, id: \.self) { Text(verbatim: $0) }
            ForEach(model.presentation.errors, id: \.self) { Text(verbatim: "⚠︎ \($0)") }
            Divider()
            Toggle(L10n.text(.menuEnabled), isOn: Binding(get: { model.enabled }, set: { model.enabled = $0 }))
            Toggle(L10n.text(.menuLaunchAtLogin), isOn: Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                .disabled(!model.loginMenu.isAvailable)
            if let hint = model.loginMenu.hint { Text(verbatim: hint) }
            if model.loginMenu.offersSettings {
                Button(L10n.text(.menuLoginSettings)) { MainAppLoginService.openSettings() }
            }
            Divider()
            Button(L10n.text(.menuQuit)) {
                AppLifetime.engine?.shutdown()
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        } label: {
            Image(systemName: model.symbolName)
                .accessibilityLabel(Text(verbatim: model.presentation.headline))
        }
    }
}

/// Keeps the engine reachable for quit and signals, which have no access to the SwiftUI state.
enum AppLifetime {
    nonisolated(unsafe) static var engine: Engine?
    nonisolated(unsafe) static var signals: [DispatchSourceSignal] = []

    static func keep(_ e: Engine) {
        engine = e
        signals = onTerminate { e.shutdown() }
    }
}
