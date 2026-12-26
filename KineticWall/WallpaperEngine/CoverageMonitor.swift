import AppKit

/// Says when to check again whether windows cover the wallpaper.
final class CoverageMonitor {
    private let workspaceNotifications: NotificationCenter
    private let onCheck: @MainActor () -> Void
    private var observers: [NotificationObserver] = []
    private var regularChecks: Task<Void, Never>?

    init(
        workspaceNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter,
        onCheck: @escaping @MainActor () -> Void
    ) {
        self.workspaceNotifications = workspaceNotifications
        self.onCheck = onCheck
    }

    deinit { regularChecks?.cancel() }

    /// On only while the answer matters, so that a paused wallpaper doesn't wake the Mac.
    var isRunning = false {
        didSet {
            guard isRunning != oldValue else { return }
            if isRunning { start() } else { stop() }
        }
    }

    private func start() {
        observers = [
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
        ].map { NotificationObserver($0, in: workspaceNotifications, action: onCheck) }
        observers.append(
            NotificationObserver(NSWindow.didChangeOcclusionStateNotification, in: .default, action: onCheck)
        )
        // Nothing reports that another app's window was moved, resized or closed. Twice a second is
        // often enough to notice Show Desktop right away, and takes 0.1% of one processor core.
        regularChecks = Task { [onCheck] in
            while (try? await Task.sleep(for: .milliseconds(500), tolerance: .milliseconds(150))) != nil { onCheck() }
        }
    }

    private func stop() {
        observers = []
        regularChecks?.cancel()
        regularChecks = nil
    }
}
