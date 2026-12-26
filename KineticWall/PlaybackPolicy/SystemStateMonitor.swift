import AppKit

/// Keeps `SystemState` up to date and reports every change.
final class SystemStateMonitor {
    /// Where the values and notifications come from. Tests replace them.
    struct Sources {
        var isOnBattery: () -> Bool = { PowerSource.isLimited }
        var isLowPowerModeOn: () -> Bool = { ProcessInfo.processInfo.isLowPowerModeEnabled }
        var heat: () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }
        var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        var notifications = NotificationCenter.default
        var workspaceNotifications = NSWorkspace.shared.notificationCenter
    }

    private(set) var state: SystemState {
        didSet { if state != oldValue { onChange(state) } }
    }

    private let sources: Sources
    private let onChange: (SystemState) -> Void
    private var observers: [NotificationObserver] = []
    private var powerSource: PowerSource?
    private var screenLock: ScreenLock?

    init(sources: Sources = Sources(), onChange: @escaping (SystemState) -> Void) {
        self.sources = sources
        self.onChange = onChange
        state = SystemState(
            isOnBattery: sources.isOnBattery(), isLowPowerModeOn: sources.isLowPowerModeOn(), heat: sources.heat(),
            reducesMotion: sources.reducesMotion()
        )

        observe(NSWorkspace.willSleepNotification) { $0.isAsleep = true }
        observe(NSWorkspace.didWakeNotification) { $0.isAsleep = false }
        observe(NSWorkspace.screensDidSleepNotification) { $0.isDisplayAsleep = true }
        observe(NSWorkspace.screensDidWakeNotification) { $0.isDisplayAsleep = false }
        observe(NSWorkspace.sessionDidResignActiveNotification) { $0.isOtherUserActive = true }
        observe(NSWorkspace.sessionDidBecomeActiveNotification) { $0.isOtherUserActive = false }
        observe(NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { $0.reducesMotion = sources.reducesMotion() }

        let readPower: @MainActor () -> Void = { [weak self] in self?.readPowerState() }
        observers += [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification]
            .map { NotificationObserver($0, in: sources.notifications, action: readPower) }
        powerSource = PowerSource(onChange: readPower)
        screenLock = ScreenLock { [weak self] isLocked in self?.state.isLocked = isLocked }
    }

    private func observe(_ name: Notification.Name, _ change: @escaping @MainActor (inout SystemState) -> Void) {
        observers.append(NotificationObserver(name, in: sources.workspaceNotifications) { [weak self] in
            guard let self else { return }
            change(&state)
        })
    }

    private func readPowerState() {
        var new = state
        new.isOnBattery = sources.isOnBattery()
        new.isLowPowerModeOn = sources.isLowPowerModeOn()
        new.heat = sources.heat()
        state = new
    }
}
