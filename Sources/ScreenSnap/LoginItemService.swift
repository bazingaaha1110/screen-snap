import Foundation
import ServiceManagement

struct LoginItemService {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    var isEnabled: Bool { status == .enabled }
    var statusText: String { Self.statusText(for: status) }

    func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        let currentStatus = service.status
        if enabled {
            guard currentStatus != .enabled, currentStatus != .requiresApproval else { return }
            do {
                try service.register()
            } catch {
                let appURL = Bundle.main.bundleURL.resolvingSymlinksInPath()
                if appURL.pathExtension != "app" || !appURL.path.hasPrefix("/Applications/") {
                    throw LoginItemError.requiresInstalledApp
                }
                throw LoginItemError.couldNotEnable
            }
        } else {
            guard currentStatus != .notRegistered, currentStatus != .notFound else { return }
            do {
                try service.unregister()
            } catch {
                throw LoginItemError.couldNotDisable
            }
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    static func statusText(for status: SMAppService.Status) -> String {
        switch status {
        case .enabled: L10n.tr("login.enabled")
        case .notRegistered: L10n.tr("login.not_registered")
        case .requiresApproval: L10n.tr("login.requires_approval")
        case .notFound: L10n.tr("login.not_found")
        @unknown default: L10n.tr("login.unknown")
        }
    }

    private enum LoginItemError: LocalizedError {
        case requiresInstalledApp
        case couldNotEnable
        case couldNotDisable

        var errorDescription: String? {
            switch self {
            case .requiresInstalledApp: L10n.tr("login.install_required")
            case .couldNotEnable: L10n.tr("login.enable_failed")
            case .couldNotDisable: L10n.tr("login.disable_failed")
            }
        }
    }
}
