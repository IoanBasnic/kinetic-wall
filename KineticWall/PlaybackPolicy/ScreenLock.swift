import Foundation

/// Reports when the screen is locked and unlocked.
///
/// macOS has no public notification for this. The two undocumented names appear only in this file.
/// If a macOS update removes them, the screen counts as unlocked. The wallpaper then still pauses
/// once macOS reports that its window is hidden.
final class ScreenLock: NSObject {
    private let center: DistributedNotificationCenter
    private let onChange: (_ isLocked: Bool) -> Void

    init(
        center: DistributedNotificationCenter = .default(),
        didLock: Notification.Name = Notification.Name("com.apple.screenIsLocked"),
        didUnlock: Notification.Name = Notification.Name("com.apple.screenIsUnlocked"),
        onChange: @escaping (_ isLocked: Bool) -> Void
    ) {
        self.center = center
        self.onChange = onChange
        super.init()
        // Without immediate delivery, macOS may hold these back while another app is active.
        center.addObserver(
            self, selector: #selector(screenDidLock), name: didLock, object: nil, suspensionBehavior: .deliverImmediately
        )
        center.addObserver(
            self, selector: #selector(screenDidUnlock), name: didUnlock, object: nil, suspensionBehavior: .deliverImmediately
        )
    }

    isolated deinit { center.removeObserver(self) }

    @objc private func screenDidLock() { onChange(true) }
    @objc private func screenDidUnlock() { onChange(false) }
}
