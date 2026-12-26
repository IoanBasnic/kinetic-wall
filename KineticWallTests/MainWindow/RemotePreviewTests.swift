import AVFoundation
import Testing
@testable import KineticWall

@MainActor
struct RemotePreviewTests {
    /// A muted sound track would still keep the Mac from going to sleep, see FINDINGS.md.
    @Test func playsOnlyThePicture() async throws {
        let clip = try await Clips.url(for: TestVideo(size: Clips.small.size, frameCount: 30, soundDuration: 1))
        defer { try? FileManager.default.removeItem(at: clip) }
        let view = RemotePlayerView(url: clip), item = try #require(view.player.currentItem)
        defer { view.stop() }
        #expect(!view.isReady && view.player.rate == 0, "Nothing plays before the sound is off")
        try await eventually("The video is ready") { view.isReady }
        func isOn(_ kind: AVMediaType) -> [Bool] { item.tracks.filter { $0.assetTrack?.mediaType == kind }.map(\.isEnabled) }
        #expect(isOn(.video) == [true] && isOn(.audio) == [false])

        view.stop()
        #expect(!view.isReady && view.player.currentItem == nil, "Nothing is loaded any more")
    }
}
