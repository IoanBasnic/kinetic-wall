import AppKit
import Testing
@testable import KineticWall

@MainActor
struct WallpaperPreviewTests {
    @Test func standsStillWhenTheUserWantsLessMotion() {
        let renderer = FakeRenderer(video: URL(filePath: "/a.mov")), preview = PreviewView(renderer: renderer)
        let window = VisibleWindow()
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
