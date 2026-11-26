import Foundation

/// Mirrors `SMAppService.Status`; DuckingCore stays free of ServiceManagement.
public enum LoginItemStatus: Equatable, Sendable {
    case notRegistered, enabled, requiresApproval, notFound
}

/// System boundary to the login item registration (`SMAppService.mainApp` in the app).
public protocol LoginItemService: AnyObject {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
}

/// What the "launch at login" part of the menu shows.
public struct LoginItemMenu: Equatable {
    public var isOn: Bool
    public var isAvailable: Bool
    /// Shown below the toggle; nil when there is nothing to say.
    public var hint: String?
    /// The user has to approve the item under System Settings › Login Items.
    public var offersSettings: Bool
}

public final class LoginItemController {
    private let service: LoginItemService
    private let isAppBundle: Bool
    private var lastError: String?

    /// `isAppBundle`: registering only means something for an .app; a bare executable reports success,
    /// but what macOS then launches at login is undefined.
    public init(service: LoginItemService, isAppBundle: Bool) {
        self.service = service
        self.isAppBundle = isAppBundle
    }

    public var menu: LoginItemMenu {
        guard isAppBundle else {
            return LoginItemMenu(isOn: false, isAvailable: false, hint: L10n.text(.loginUnavailable), offersSettings: false)
        }
        let status = service.status
        let needsApproval = status == .requiresApproval
        let hint = lastError.map { L10n.format(.loginFailed, $0) } ?? (needsApproval ? L10n.text(.loginNeedsApproval) : nil)
        return LoginItemMenu(isOn: status == .enabled || needsApproval, isAvailable: true, hint: hint,
                             offersSettings: needsApproval)
    }

    public func set(_ on: Bool) {
        guard isAppBundle, on != menu.isOn else { return }
        do {
            try on ? service.register() : service.unregister()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }
}
