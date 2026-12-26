import AppKit

/// A window the size of a display that sits above the system wallpaper and below the desktop icons.
final class WallpaperWindow: NSWindow {
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)

        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        // Shown on every Space, left in place by Mission Control, skipped by ⌘`.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        // Clicks go to the desktop underneath.
        ignoresMouseEvents = true

        // Hiding the app with ⌘H must not take the wallpaper away.
        canHide = false
        isExcludedFromWindowsMenu = true
        isMovable = false
        isRestorable = false
        tabbingMode = .disallowed
        animationBehavior = .none
        hasShadow = false
        backgroundColor = .black
        // Swift frees the window once nothing uses it. AppKit must not do so as well.
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// AppKit would otherwise be free to move the window off the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
