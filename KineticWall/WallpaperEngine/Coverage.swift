import AppKit

/// Finds displays whose wallpaper can't be seen because windows cover it.
final class Coverage {
    /// Part of the usable desktop that must be covered. Leaves room for the gaps between tiled windows.
    nonisolated static let threshold = 0.95

    /// Remembers which processes are normal apps. Asking macOS again each time would take ten times
    /// as much power as the rest of the check.
    private var isNormalApp: [pid_t: Bool] = [:]
    private var observers: [NotificationObserver] = []

    init(workspaceNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        observers = [
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
        ].map { name in
            NotificationObserver(name, in: workspaceNotifications) { [weak self] in self?.isNormalApp = [:] }
        }
    }

    /// - Parameter wallpapers: The wallpaper window of each display.
    func coveredDisplays(among displays: [Display], wallpapers: [DisplayID: NSWindow]) -> Set<DisplayID> {
        let windows = openWindows()
        let covered = displays.filter { display in
            // macOS knows for certain when nothing of our window is left, for example behind a
            // full-screen app or the screen saver. But it still counts as visible behind a
            // slightly see-through window, or if only the strip under the menu bar shows.
            if let wallpaper = wallpapers[display.id], wallpaper.isVisible, !wallpaper.occlusionState.contains(.visible) {
                return true
            }
            return Self.share(of: display.usableFrame, coveredBy: windows) >= Self.threshold
        }
        return Set(covered.map(\.id))
    }

    /// How much of `area` the rectangles cover together, from 0 to 1.
    nonisolated static func share(of area: CGRect, coveredBy rectangles: [CGRect]) -> Double {
        guard !area.isEmpty else { return 0 }
        if rectangles.contains(where: { $0.contains(area) }) { return 1 }

        // Cut the area along every edge. Each piece is then covered completely or not at all.
        let parts = rectangles.map { $0.intersection(area) }.filter { !$0.isEmpty }
        let columns = Set(parts.flatMap { [$0.minX, $0.maxX] }).sorted()
        let rows = Set(parts.flatMap { [$0.minY, $0.maxY] }).sorted()
        var covered = 0.0
        for (left, right) in zip(columns, columns.dropFirst()) {
            for (bottom, top) in zip(rows, rows.dropFirst()) {
                let middle = CGPoint(x: (left + right) / 2, y: (bottom + top) / 2)
                if parts.contains(where: { $0.contains(middle) }) {
                    covered += (right - left) * (top - bottom)
                }
            }
        }
        return covered / (area.width * area.height)
    }

    /// The frames of all windows on screen that belong to normal apps, in AppKit's global coordinates.
    ///
    /// This only reads positions, which needs no permission. Titles or contents would.
    func openWindows() -> [CGRect] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[CFString: Any]],
            // The window list measures from the top of the main display, AppKit from its bottom.
            let mainDisplay = NSScreen.screens.first
        else { return [] }

        // Games can place their windows above the menu bar. Menus and pop-ups are higher still.
        let levels = 0..<Int(CGWindowLevelForKey(.popUpMenuWindow))
        return list.compactMap { window in
            guard let level = window[kCGWindowLayer] as? Int, levels.contains(level),
                  let opacity = window[kCGWindowAlpha] as? Double, opacity > 0.9,
                  let bounds = window[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  let owner = window[kCGWindowOwnerPID] as? pid_t, belongsToNormalApp(owner)
            else { return nil }
            return CGRect(
                x: frame.minX, y: mainDisplay.frame.maxY - frame.maxY, width: frame.width, height: frame.height
            )
        }
    }

    /// False for the Dock, Notification Center and similar. They own invisible windows as large as the display.
    private func belongsToNormalApp(_ process: pid_t) -> Bool {
        if let known = isNormalApp[process] { return known }
        let app = NSRunningApplication(processIdentifier: process)
        let isNormal = app?.activationPolicy == .regular && app?.isHidden == false
        isNormalApp[process] = isNormal
        return isNormal
    }
}
