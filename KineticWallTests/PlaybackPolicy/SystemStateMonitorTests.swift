import AppKit
import IOKit.ps
import Testing
@testable import KineticWall

@MainActor
struct SystemStateMonitorTests {
    /// A Mac whose state the test controls.
    @MainActor
    private final class PretendMac {
        var isOnBattery = false
        var isLowPowerModeOn = false
        var heat = ProcessInfo.ThermalState.nominal
        var reducesMotion = false
        let notifications = NotificationCenter()
        let workspaceNotifications = NotificationCenter()
        private(set) var reports: [SystemState] = []
        private(set) lazy var monitor = SystemStateMonitor(sources: .init(
            isOnBattery: { [unowned self] in isOnBattery },
            isLowPowerModeOn: { [unowned self] in isLowPowerModeOn },
            heat: { [unowned self] in heat },
            reducesMotion: { [unowned self] in reducesMotion },
            notifications: notifications,
            workspaceNotifications: workspaceNotifications
        )) { [unowned self] in reports.append($0) }
    }

    @Test func startsWithTheCurrentPowerState() {
        let mac = PretendMac()
        mac.isOnBattery = true
        mac.isLowPowerModeOn = true
        mac.heat = .serious
        #expect(mac.monitor.state == SystemState(isOnBattery: true, isLowPowerModeOn: true, heat: .serious))
        #expect(mac.reports.isEmpty)
    }

    @Test(arguments: [
        (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, SystemState(isAsleep: true)),
        (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, SystemState(isDisplayAsleep: true)),
        (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, SystemState(isOtherUserActive: true)),
    ])
    func followsTheWorkspace(begin: Notification.Name, end: Notification.Name, during: SystemState) {
        let mac = PretendMac()
        #expect(mac.monitor.state == SystemState())
        mac.workspaceNotifications.post(name: begin, object: nil)
        // Checked without waiting: the Mac falls asleep right after its notification.
        #expect(mac.reports == [during])
        mac.workspaceNotifications.post(name: begin, object: nil)
        #expect(mac.reports.count == 1, "Nothing changed the second time")
        mac.workspaceNotifications.post(name: end, object: nil)
        #expect(mac.reports == [during, SystemState()])
    }

    @Test(arguments: [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification])
    func readsThePowerStateAgain(after name: Notification.Name) {
        let mac = PretendMac()
        #expect(mac.monitor.state == SystemState())
        mac.isLowPowerModeOn = true
        mac.heat = .critical
        mac.isOnBattery = true
        mac.notifications.post(name: name, object: nil)
        #expect(mac.reports == [SystemState(isOnBattery: true, isLowPowerModeOn: true, heat: .critical)])
    }

    @Test func noticesReducedMotionAtOnce() {
        let mac = PretendMac()
        #expect(!mac.monitor.state.reducesMotion)
        mac.reducesMotion = true
        mac.workspaceNotifications.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        #expect(mac.reports == [SystemState(reducesMotion: true)])
    }

    @Test func theRealPowerSourceMatchesWhatElseMacOSReports() {
        #expect(PowerSource.isLimited == (IOPSGetTimeRemainingEstimate() != kIOPSTimeRemainingUnlimited))
    }
}

@MainActor
struct ScreenLockTests {
    /// Uses other names than the real ones, because password managers and other apps react to those.
    @Test func reportsLockingAndUnlocking() async throws {
        let id = UUID().uuidString
        let didLock = Notification.Name("KineticWallTests.locked.\(id)"), didUnlock = Notification.Name("KineticWallTests.unlocked.\(id)")
        let center = DistributedNotificationCenter.default()
        var reports: [Bool] = []
        var lock: ScreenLock? = ScreenLock(didLock: didLock, didUnlock: didUnlock) { reports.append($0) }

        center.postNotificationName(didLock, object: nil)
        try await eventually("Locking is reported") { reports == [true] }
        center.postNotificationName(didUnlock, object: nil)
        try await eventually("Unlocking is reported") { reports == [true, false] }

        lock = nil
        center.postNotificationName(didLock, object: nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(reports == [true, false], "Reported after it was released")
        _ = lock
    }
}
