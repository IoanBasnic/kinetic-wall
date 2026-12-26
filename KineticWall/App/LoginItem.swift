import AppKit
import Observation
import ServiceManagement

/// Opens the app when the user logs in. macOS keeps this setting, and the user can also change it
/// in System Settings.
@Observable
final class LoginItem {
    /// The functions of macOS that this uses. Tests replace them.
    struct Service {
        var status: () -> SMAppService.Status = { SMAppService.mainApp.status }
        var register: () throws -> Void = { try SMAppService.mainApp.register() }
        var unregister: () throws -> Void = { try SMAppService.mainApp.unregister() }
    }

    /// Whether the user has asked for it. macOS may still want the user's permission.
    private(set) var isOn = false
    private(set) var needsPermission = false
    /// Why the last change failed, in words for the user.
    private(set) var problem: String?
    @ObservationIgnored private let service: Service

    init(service: Service = Service()) {
        self.service = service
        refresh()
    }

    func turn(on: Bool) {
        problem = nil
        do {
            try on ? service.register() : service.unregister()
        } catch {
            problem = error.localizedDescription
        }
        refresh()
        // macOS reports an error as well when it only waits for permission.
        if needsPermission { problem = nil }
    }

    /// Reads the setting again. The user may have changed it in System Settings.
    func refresh() {
        let status = service.status()
        needsPermission = status == .requiresApproval
        isOn = status == .enabled || needsPermission
    }

    /// Whether the app was just started by the login item. Only valid in `applicationDidFinishLaunching`.
    static var launchedApp: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == AEEventID(kAEOpenApplication)
            && event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
}
