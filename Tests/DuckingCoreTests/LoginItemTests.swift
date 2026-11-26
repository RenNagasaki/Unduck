@testable import DuckingCore
import Foundation
import Testing

private final class FakeLoginService: LoginItemService {
    struct Refused: LocalizedError { var errorDescription: String? { "refused" } }

    var status: LoginItemStatus
    var registerResult: LoginItemStatus = .enabled
    var fails = false
    private(set) var calls: [String] = []

    init(_ status: LoginItemStatus) { self.status = status }

    func register() throws {
        calls.append("register")
        if fails { throw Refused() }
        status = registerResult
    }

    func unregister() throws {
        calls.append("unregister")
        if fails { throw Refused() }
        status = .notRegistered
    }
}

@Suite struct LoginItemTests {
    @Test func menuFollowsRegistrationStatus() {
        let cases: [(LoginItemStatus, isOn: Bool, offersSettings: Bool, hint: String?)] = [
            (.notRegistered, false, false, nil),
            (.notFound, false, false, nil),
            (.enabled, true, false, nil),
            (.requiresApproval, true, true, L10n.text(.loginNeedsApproval)),
        ]
        for c in cases {
            let menu = LoginItemController(service: FakeLoginService(c.0), isAppBundle: true).menu
            #expect(menu == LoginItemMenu(isOn: c.isOn, isAvailable: true, hint: c.hint, offersSettings: c.offersSettings),
                    "\(c.0)")
        }
    }

    @Test func outsideAnAppBundleNothingIsRegistered() {
        let service = FakeLoginService(.enabled)
        let controller = LoginItemController(service: service, isAppBundle: false)
        controller.set(true)
        controller.set(false)
        #expect(service.calls.isEmpty)
        #expect(controller.menu == LoginItemMenu(isOn: false, isAvailable: false, hint: L10n.text(.loginUnavailable),
                                                 offersSettings: false))
    }

    @Test func switchingOnRegistersAndOffUnregisters() {
        let service = FakeLoginService(.notRegistered)
        let controller = LoginItemController(service: service, isAppBundle: true)
        controller.set(true)
        #expect(service.status == .enabled)
        #expect(controller.menu.isOn)
        controller.set(false)
        #expect(service.status == .notRegistered)
        #expect(service.calls == ["register", "unregister"])
    }

    @Test func approvalPendingCountsAsOnSoSwitchingOffUnregisters() {
        let service = FakeLoginService(.notRegistered)
        service.registerResult = .requiresApproval
        let controller = LoginItemController(service: service, isAppBundle: true)
        controller.set(true)
        controller.set(true)
        #expect(service.calls == ["register"])
        controller.set(false)
        #expect(service.status == .notRegistered)
    }

    @Test func failureIsShownAndClearedByTheNextSuccess() {
        let service = FakeLoginService(.notRegistered)
        service.fails = true
        let controller = LoginItemController(service: service, isAppBundle: true)
        controller.set(true)
        #expect(controller.menu == LoginItemMenu(isOn: false, isAvailable: true,
                                                 hint: L10n.format(.loginFailed, "refused"), offersSettings: false))
        service.fails = false
        controller.set(true)
        #expect(controller.menu == LoginItemMenu(isOn: true, isAvailable: true, hint: nil, offersSettings: false))
    }

    @Test(arguments: L10n.languages)
    func failureTextKeepsItsPlaceholder(language: String) throws {
        let path = try #require(L10n.bundle.path(forResource: "Localizable", ofType: "strings",
                                                 inDirectory: nil, forLocalization: language))
        let table = try #require(NSDictionary(contentsOfFile: path) as? [String: String])
        #expect(table["login.failed"]?.contains("%@") == true)
    }
}
