import AppKit
import Testing
@testable import KineticWall

@MainActor
struct WallpaperPreviewTests {
    /// Counts as visible without being on the screen.
    private final class VisibleWindow: NSWindow {
        override var occlusionState: NSWindow.OcclusionState { .visible }
    }

    @Test func standsStillWhenTheUserWantsLessMotion() {
        let renderer = FakeRenderer(video: URL(filePath: "/a.mov")), preview = PreviewView(renderer: renderer)
        let window = VisibleWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        #expect(renderer.playback == .paused, "It is in no window yet")
        window.contentView = preview
        #expect(renderer.playback == .full)
        preview.isStill = true
        #expect(renderer.playback == .paused)
        preview.isStill = false
        #expect(renderer.playback == .full)
        window.contentView = nil
        #expect(renderer.playback == .paused)
        preview.stop()
        #expect(renderer.isTornDown)
    }
}
