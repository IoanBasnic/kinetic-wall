import Foundation

/// Runs `action` for every notification with a given name, until this object is released.
final class NotificationObserver {
    private let center: NotificationCenter
    private let token: any NSObjectProtocol

    /// - Parameter object: Only listens to this object. Nil for all of them.
    init(_ name: Notification.Name, in center: NotificationCenter, from object: AnyObject? = nil, action: @escaping @MainActor () -> Void) {
        self.center = center
        token = center.addObserver(forName: name, object: object, queue: .main) { _ in
            MainActor.assumeIsolated { action() }
        }
    }

    isolated deinit { center.removeObserver(token) }
}
