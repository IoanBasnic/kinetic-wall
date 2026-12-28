import AppKit

/// Counts as visible without being on the screen. What plays in it doesn't disturb anybody.
final class VisibleWindow: NSWindow {
    override var occlusionState: NSWindow.OcclusionState { .visible }

    init(size: CGSize = .zero, styleMask: NSWindow.StyleMask = .borderless) {
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: styleMask, backing: .buffered, defer: true)
        isReleasedWhenClosed = false
    }
}
