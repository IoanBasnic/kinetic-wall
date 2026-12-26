import AppKit
import Testing
@testable import KineticWall

@MainActor
struct DisplayMonitorTests {
    private let screens = NotificationCenter()
    private let workspace = NotificationCenter()

    private func postDisplayChange() {
        screens.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @Test func aBurstOfChangesIsReportedOnce() async throws {
        var reports = 0
        let monitor = DisplayMonitor(
            settleTime: .milliseconds(100), notifications: screens, workspaceNotifications: workspace
        ) { reports += 1 }

        for _ in 0..<5 { postDisplayChange() }
        #expect(reports == 0, "Reported before the displays settled")
        try await eventually("The change is reported") { reports > 0 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(reports == 1)

        postDisplayChange()
        try await eventually("A later change is reported again") { reports == 2 }
        withExtendedLifetime(monitor) {}
    }

    @Test func displaysAreCheckedAfterWaking() async throws {
        var reports = 0
        let monitor = DisplayMonitor(
            settleTime: .milliseconds(10), notifications: screens, workspaceNotifications: workspace
        ) { reports += 1 }
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await eventually("The displays are checked") { reports == 1 }
        withExtendedLifetime(monitor) {}
    }

    @Test func nothingIsReportedOnceReleased() async throws {
        var reports = 0
        var monitor: DisplayMonitor? = DisplayMonitor(
            settleTime: .milliseconds(20), notifications: screens, workspaceNotifications: workspace
        ) { reports += 1 }
        weak let released = monitor

        postDisplayChange()
        monitor = nil
        #expect(released == nil)
        postDisplayChange()
        try await Task.sleep(for: .milliseconds(100))
        #expect(reports == 0)
    }
}
