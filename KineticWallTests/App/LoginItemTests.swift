import Foundation
import ServiceManagement
import Testing
@testable import KineticWall

@MainActor
struct LoginItemTests {
    /// Stands in for macOS, so that tests don't change the login items of this Mac.
    @MainActor
    private final class FakeService {
        var status = SMAppService.Status.notRegistered
        var statusAfterRegistering = SMAppService.Status.enabled
        var error: (any Error)?

        var service: LoginItem.Service {
            LoginItem.Service(
                status: { self.status },
                register: {
                    self.status = self.statusAfterRegistering
                    if let error = self.error { throw error }
                },
                unregister: {
                    if let error = self.error { throw error }
                    self.status = .notRegistered
                }
            )
        }
    }

    private let mac = FakeService()

    @Test func turningItOnAndOff() {
        let item = LoginItem(service: mac.service)
        #expect(!item.isOn)
        item.turn(on: true)
        #expect(item.isOn && !item.needsPermission && item.problem == nil)
        item.turn(on: false)
        #expect(!item.isOn)
    }

    @Test func macOSMayAskForPermissionFirst() {
        let item = LoginItem(service: mac.service)
        mac.statusAfterRegistering = .requiresApproval
        mac.error = CocoaError(.fileWriteNoPermission)
        item.turn(on: true)
        #expect(item.isOn && item.needsPermission)
        #expect(item.problem == nil, "Asking for permission is not a failure")

        mac.status = .enabled
        item.refresh()
        #expect(item.isOn && !item.needsPermission)
    }

    @Test func aFailureIsReportedAndTheSwitchGoesBack() {
        let item = LoginItem(service: mac.service)
        mac.statusAfterRegistering = .notFound
        mac.error = CocoaError(.fileNoSuchFile)
        item.turn(on: true)
        #expect(!item.isOn)
        #expect(item.problem != nil)

        mac.error = nil
        mac.statusAfterRegistering = .enabled
        item.turn(on: true)
        #expect(item.isOn && item.problem == nil)
    }

    @Test func aChangeInSystemSettingsIsNoticed() {
        mac.status = .enabled
        let item = LoginItem(service: mac.service)
        #expect(item.isOn)
        mac.status = .notRegistered
        item.refresh()
        #expect(!item.isOn)
    }

    @Test func startingTheTestsIsNotALogin() {
        #expect(!LoginItem.launchedApp)
    }
}
