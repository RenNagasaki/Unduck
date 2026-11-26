import AppKit
import DuckingCore
import Observation
import SwiftUI

@MainActor @Observable
final class MenuModel {
    private(set) var presentation = MenuPresentation(ControllerSnapshot())
    private let engine: Engine
    private var timer: Timer?

    init(engine: Engine) {
        self.engine = engine
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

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
        _model = State(initialValue: MenuModel(engine: engine))
    }

    var body: some Scene {
        MenuBarExtra {
            Text(verbatim: model.presentation.headline)
            ForEach(model.presentation.deviceLines, id: \.self) { Text(verbatim: $0) }
            ForEach(model.presentation.errors, id: \.self) { Text(verbatim: "⚠︎ \($0)") }
            Divider()
            Toggle(L10n.text(.menuEnabled), isOn: Binding(get: { model.enabled }, set: { model.enabled = $0 }))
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
