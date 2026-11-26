@testable import DuckingCore
import Foundation
import Testing

@Suite struct LocalizationTests {
    private func table(_ language: String) throws -> [String: String] {
        let path = try #require(L10n.bundle.path(forResource: "Localizable", ofType: "strings",
                                                 inDirectory: nil, forLocalization: language))
        return try #require(NSDictionary(contentsOfFile: path) as? [String: String])
    }

    @Test(arguments: L10n.languages)
    func everyKeyIsTranslated(language: String) throws {
        let strings = try table(language)
        let missing = L10nKey.allCases.map(\.rawValue).filter { (strings[$0] ?? "").isEmpty }
        #expect(missing.isEmpty, "fehlt in \(language): \(missing)")
        let unused = Set(strings.keys).subtracting(L10nKey.allCases.map(\.rawValue))
        #expect(unused.isEmpty, "unbenutzt in \(language): \(unused.sorted())")
    }

    @Test(arguments: L10n.languages)
    func deviceLineKeepsAllThreePlaceholders(language: String) throws {
        let line = try #require(table(language)["device.line"])
        #expect(["%1$@", "%2$@", "%3$@"].allSatisfy(line.contains))
    }

    @Test func picksLanguageFromPreferences() {
        #expect(L10n.language(for: ["de-DE", "en-DE"]) == "de")
        #expect(L10n.language(for: ["en-US"]) == "en")
        #expect(L10n.language(for: ["fr-FR"]) == "en")
    }

    @Test func languagesDiffer() throws {
        #expect(try table("de")["menu.quit"] != table("en")["menu.quit"])
    }
}

@Suite struct MenuPresentationTests {
    private func snapshot(enabled: Bool = true, session: Bool = false, devices: [DeviceStatus] = [],
                          errors: [String] = []) -> ControllerSnapshot {
        var s = ControllerSnapshot()
        s.enabled = enabled
        s.session = session
        s.callActive = session
        s.devices = devices
        s.errors = errors
        return s
    }

    @Test func symbolFollowsTheState() {
        let dev = DeviceStatus(device: 2, name: "Out", duckingDb: -16, gainDb: 16)
        #expect(MenuPresentation(snapshot(enabled: false, session: true, devices: [dev])).symbol == .off)
        #expect(MenuPresentation(snapshot()).symbol == .waiting)
        #expect(MenuPresentation(snapshot(session: true)).symbol == .waiting)
        #expect(MenuPresentation(snapshot(session: true, devices: [dev])).symbol == .compensating)
        #expect(MenuPresentation(snapshot(session: true, devices: [dev], errors: ["x"])).symbol == .error)
        #expect(MenuPresentation(snapshot(errors: ["x"])).symbol == .error)
    }

    @Test func headlineDistinguishesCallWithoutOtherAudio() {
        let dev = DeviceStatus(device: 2, name: "Out")
        #expect(MenuPresentation(snapshot(session: true)).headline == L10n.text(.statusCallIdle))
        #expect(MenuPresentation(snapshot(session: true, devices: [dev])).headline == L10n.text(.statusCall))
    }

    @Test func deviceLineShowsNameDuckingAndSignedGain() {
        let p = MenuPresentation(snapshot(session: true, devices: [
            DeviceStatus(device: 2, name: "Out", duckingDb: -16.04, gainDb: 16.04, limited: 3),
        ]))
        let expected = L10n.format(.deviceLine, "Out", MenuPresentation.decibels(-16.04), MenuPresentation.decibels(16.04, signed: true))
        #expect(p.deviceLines == ["\(expected) (\(L10n.text(.deviceLimited)))"])
        #expect(p.deviceLines[0].hasPrefix("Out: "))
    }

    @Test func decibelsHaveOneDecimalAndExplicitPlusForGain() {
        let plus = MenuPresentation.decibels(16.04, signed: true)
        #expect(plus.hasPrefix("+") && plus.hasSuffix("0") && plus.count == 5)
        #expect(MenuPresentation.decibels(0, signed: true).hasPrefix("0"))
    }
}
