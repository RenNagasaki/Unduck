import Foundation

/// Every visible text (menu bar and terminal). Translations: `Resources/<de|en>.lproj/Localizable.strings`;
/// a test checks that every key exists in every language.
public enum L10nKey: String, CaseIterable, Sendable {
    case appName = "app.name"
    case statusOff = "status.off"
    case statusWaiting = "status.waiting"
    case statusCall = "status.call"
    case statusCallIdle = "status.callIdle"
    case deviceLine = "device.line"
    case deviceLimited = "device.limited"
    case menuEnabled = "menu.enabled"
    case menuQuit = "menu.quit"
    case menuLaunchAtLogin = "menu.launchAtLogin"
    case menuLoginSettings = "menu.loginSettings"
    case loginNeedsApproval = "login.needsApproval"
    case loginUnavailable = "login.unavailable"
    case loginFailed = "login.failed"
    case errorTap = "error.tap"
    case errorAggregate = "error.aggregate"
    case errorIO = "error.io"
    case errorDevice = "error.device"
    case errorPilot = "error.pilot"
    case errorPilotExited = "error.pilotExited"
    case errorLayout = "error.layout"
    case cliUsage = "cli.usage"
    case measureHeader = "measure.header"
    case measureColumns = "measure.columns"
    case valueYes = "value.yes"
    case valueNo = "value.no"
}

public enum L10n {
    public static let bundle = Bundle.module
    public static let languages = ["de", "en"]

    /// Chosen by hand: a bare executable (`swift run`, the pilot child) would otherwise get the
    /// development language instead of the system language.
    static func language(for preferences: [String]) -> String {
        Bundle.preferredLocalizations(from: languages, forPreferences: preferences).first ?? "en"
    }

    private static let localized: Bundle = {
        let code = language(for: Locale.preferredLanguages)
        return bundle.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? bundle
    }()

    public static func text(_ key: L10nKey) -> String {
        localized.localizedString(forKey: key.rawValue, value: nil, table: nil)
    }

    public static func format(_ key: L10nKey, _ args: CVarArg...) -> String {
        String(format: text(key), locale: Locale.current, arguments: args)
    }
}

/// What the menu bar shows for a controller snapshot.
public struct MenuPresentation: Equatable {
    public enum Symbol: Equatable { case off, waiting, compensating, error }

    public var symbol: Symbol
    public var headline: String
    public var deviceLines: [String]
    public var errors: [String]

    public init(_ s: ControllerSnapshot) {
        if !s.enabled {
            symbol = .off
            headline = L10n.text(.statusOff)
        } else if !s.session {
            symbol = s.errors.isEmpty ? .waiting : .error
            headline = L10n.text(.statusWaiting)
        } else {
            symbol = s.errors.isEmpty ? (s.devices.isEmpty ? .waiting : .compensating) : .error
            headline = L10n.text(s.devices.isEmpty ? .statusCallIdle : .statusCall)
        }
        deviceLines = s.devices.map { d in
            let line = L10n.format(.deviceLine, d.name, Self.decibels(d.duckingDb), Self.decibels(d.gainDb, signed: true))
            return d.limited > 0 ? "\(line) (\(L10n.text(.deviceLimited)))" : line
        }
        errors = s.errors
    }

    static func decibels(_ value: Double, signed: Bool = false) -> String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
        return signed ? value.formatted(style.sign(strategy: .always(includingZero: false))) : value.formatted(style)
    }
}
