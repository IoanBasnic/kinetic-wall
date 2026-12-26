import AppKit

/// Reports when displays are connected, removed, rearranged or resized.
final class DisplayMonitor {
    private let settleTime: Duration
    private let onChange: @MainActor () -> Void
    private var observers: [NotificationObserver] = []
    private var pendingReport: Task<Void, Never>?

    /// - Parameter settleTime: Connecting one display can post several notifications.
    ///   Only one change is reported, once none has arrived for this long.
    init(
        settleTime: Duration = .milliseconds(300),
        notifications: NotificationCenter = .default,
        workspaceNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter,
        onChange: @escaping @MainActor () -> Void
    ) {
        self.settleTime = settleTime
        self.onChange = onChange
        let displaysMayHaveChanged: @MainActor () -> Void = { [weak self] in self?.report() }
        observers = [
            NotificationObserver(
                NSApplication.didChangeScreenParametersNotification, in: notifications, action: displaysMayHaveChanged
            ),
            // Displays may have been connected or removed while the Mac was asleep.
            NotificationObserver(
                NSWorkspace.didWakeNotification, in: workspaceNotifications, action: displaysMayHaveChanged
            ),
        ]
    }

    deinit { pendingReport?.cancel() }

    private func report() {
        pendingReport?.cancel()
        pendingReport = Task { [weak self, settleTime] in
            guard (try? await Task.sleep(for: settleTime)) != nil else { return }
            self?.onChange()
        }
    }
}
