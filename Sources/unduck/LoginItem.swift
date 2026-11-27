import DuckingCore
import Foundation
import ServiceManagement

final class MainAppLoginService: LoginItemService {
    private let service = SMAppService.mainApp

    var status: LoginItemStatus {
        switch service.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        default: .notRegistered
        }
    }

    func register() throws { try service.register() }
    func unregister() throws { try service.unregister() }

    static func openSettings() { SMAppService.openSystemSettingsLoginItems() }

    static var runsFromAppBundle: Bool { Bundle.main.bundleURL.pathExtension == "app" }
}
