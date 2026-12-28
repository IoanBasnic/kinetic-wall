import AppKit
import Testing
@testable import KineticWall

extension OnScreen {
    /// Records what the preview of the Creator really shows.
    @MainActor
    @Suite(.enabled(if: OnScreen.isVisible, "The Mac must be awake and unlocked"))
    struct EditPreviewTests {
        /// Below all other windows. It counts as visible even if they cover it.
        private final class TestWindow: NSWindow {
            override var occlusionState: NSWindow.OcclusionState { .visible }

            init(_ view: NSView) {
                super.init(contentRect: CGRect(x: 0, y: 0, width: 320, height: 180), styleMask: .borderless, backing: .buffered, defer: false)
                level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
                ignoresMouseEvents = true
                isReleasedWhenClosed = false
                contentView = view
                orderFrontRegardless()
            }
        }

        private let clip = TestVideo(size: CGSize(width: 320, height: 180), frameCount: 90)

        private func showing(_ edit: VideoEdit, _ body: (EditPreview, NSWindow) async throws -> Void) async throws {
            let file = try await Clips.url(for: clip)
            defer { try? FileManager.default.removeItem(at: file) }
            let preview = EditPreview(file: file, details: try await VideoFile.details(of: file), startsPlaying: true), window = TestWindow(preview.view)
            defer { preview.stop(); window.close() }
            preview.show(edit)
            try await eventually("It plays") { preview.time > 0 }
            try await body(preview, window)
        }

        /// Waits until another video has taken the place of the one that is visible now.
        private func replacing(_ preview: EditPreview, by change: () -> Void) async throws {
            let old = try #require(preview.view.subviews.first)
            change()
            try await eventually("The new one plays") { !preview.view.subviews.contains(old) && preview.time > 0 }
        }

        /// Whether a still picture lies on top of the video.
        private func isCovered(_ preview: EditPreview) -> Bool {
            preview.view.layer?.sublayers?.contains { $0.zPosition == 1 && !$0.isHidden } == true
        }

        private func numbers(_ window: NSWindow, for seconds: Double) async throws -> [Int?] {
            try await WindowRecorder.record(window, showing: clip, for: .seconds(seconds)).map(\.number)
        }

        @Test func playsOnlyThePartThatIsUsed() async throws {
            try await showing(VideoEdit(start: 1, end: 2)) { _, window in
                let numbers = try await numbers(window, for: 1.4)
                #expect(numbers.allSatisfy { (30...59).contains($0 ?? -1) }, "\(numbers)")
                #expect(zip(numbers, numbers.dropFirst()).contains { $0 == 59 && $1 == 30 }, "It starts over: \(numbers)")
            }
        }

        /// With “Reduce motion”, nothing moves before the user wants it to.
        @Test func canWaitForTheUser() async throws {
            let file = try await Clips.url(for: clip)
            defer { try? FileManager.default.removeItem(at: file) }
            let preview = EditPreview(file: file, details: try await VideoFile.details(of: file), startsPlaying: false)
            let window = TestWindow(preview.view)
            defer { preview.stop(); window.close() }
            preview.show(VideoEdit(start: 0, end: 2))
            try await Task.sleep(for: .milliseconds(600))
            #expect(!preview.isPlaying && preview.time == 0)
            #expect(try await numbers(window, for: 0.2) == [0], "The first picture is there")
            preview.togglePlayback()
            try await eventually("It plays") { preview.time > 0 }
        }

        @Test func croppingDoesNotInterruptIt() async throws {
            var edit = VideoEdit(start: 0, end: 3)
            try await showing(edit) { preview, _ in
                let player = try #require(preview.view.subviews.first)
                (edit.zoom, edit.center, edit.aspectRatio, edit.limit) = (2, .zero, 1, .fullHD)
                preview.show(edit)
                try await Task.sleep(for: .milliseconds(400))
                #expect(preview.view.subviews == [player])
            }
        }

        @Test func aNewLoopPointIsShownAtOnce() async throws {
            try await showing(VideoEdit(start: 0, end: 3)) { preview, window in
                try await replacing(preview) { preview.show(VideoEdit(start: 0, end: 2.5)) }
                #expect(preview.time >= 1, "It starts one and a half seconds before the loop")
                let numbers = try await numbers(window, for: 1.8)
                #expect(zip(numbers, numbers.dropFirst()).contains { $0 == 74 && $1 == 0 }, "\(numbers)")
            }
        }

        /// While a handle is dragged, the frame below it is visible, and nothing moves.
        @Test func theOriginalCoversTheWallpaper() async throws {
            var edit = VideoEdit(start: 0, end: 3)
            try await showing(edit) { preview, window in
                for frame in [40, 41, 7] { preview.showOriginal(at: (Double(frame) + 0.5) / 30) }
                try await eventually("The picture appears") { isCovered(preview) }
                #expect(try await numbers(window, for: 0.4) == [7], "Only the last one matters")

                edit.setStart(2)
                preview.show(edit)
                #expect(try await numbers(window, for: 0.4) == [7], "The wallpaper waits")

                try await replacing(preview) { preview.showOriginal(at: nil) }
                #expect(!isCovered(preview))
                let numbers = try await numbers(window, for: 0.3)
                #expect(numbers.allSatisfy { (60...89).contains($0 ?? -1) }, "\(numbers)")
            }
        }

        @Test func aGlanceEndsByItself() async throws {
            try await showing(VideoEdit(start: 0, end: 3)) { preview, _ in
                preview.glance(at: 2)
                try await eventually("The picture appears") { isCovered(preview) }
                let time = preview.time
                try await eventually("It disappears, and the video goes on") { !isCovered(preview) && preview.time != time }
            }
        }

        @Test func pausingAndJumping() async throws {
            try await showing(VideoEdit(start: 0.5, end: 3, speed: 0.5)) { preview, window in
                preview.togglePlayback()
                preview.jump(to: 2)
                try await Task.sleep(for: .milliseconds(300))
                #expect(!preview.isPlaying && preview.time == 2)
                #expect(try await numbers(window, for: 0.3) == [45], "Half a second plus half of two seconds")
                preview.showLoop()
                #expect(preview.isPlaying && preview.time == 3.5)
            }
        }

        @Test func stoppingFreesTheVideoAndShowingLoadsItAgain() async throws {
            let edit = VideoEdit(start: 0, end: 3)
            try await showing(edit) { preview, _ in
                preview.stop()
                #expect(preview.view.subviews.isEmpty && preview.time == 0)
                preview.show(edit)
                try await eventually("It plays again") { preview.time > 0 }
            }
        }
    }
}

@MainActor
struct EditPreviewPictureTests {
    private let clip = TestVideo(size: CGSize(width: 320, height: 180), frameCount: 61, pattern: .brightness)

    private func withPreview(_ body: (EditPreview) async throws -> Void) async throws {
        let file = try await Clips.url(for: clip)
        defer { try? FileManager.default.removeItem(at: file) }
        try await body(EditPreview(file: file, details: try await VideoFile.details(of: file), startsPlaying: true))
    }

    private func brightness(of image: CGImage) -> Double {
        let color = DominantColor(of: image)
        return (color.red + color.green + color.blue) / 3
    }

    /// The picture for the thumbnail is the one that the finished wallpaper shows at this time.
    @Test func picturesShowTheWallpaper() async throws {
        try await withPreview { preview in
            let edit = VideoEdit(start: 0.5, end: 2, speed: 2, aspectRatio: 1)
            let picture = try #require(await preview.picture(of: edit, at: 0.5))
            #expect(picture.width == 180 && picture.height == 180)
            #expect(abs(brightness(of: picture) - 0.75) < 0.03, "Half a second plus twice half a second")
        }
    }

    @Test func theFilmstripCoversTheWholeVideo() async throws {
        try await withPreview { preview in
            await preview.loadFilmstrip(count: 8)
            let values = preview.filmstrip.map(brightness)
            #expect(values.count == 8 && values == values.sorted())
            // It may take a neighboring frame that is quicker to get, but not the next picture.
            #expect(values.enumerated().allSatisfy { abs($1 - (Double($0) + 0.5) / 8) < 0.15 }, "\(values)")
        }
    }
}

/// Several pages can show the same preview, because SwiftUI sometimes makes a page twice.
@MainActor
struct EditPreviewPageTests {
    private let edit = VideoEdit(start: 0, end: 2)

    private func withPreview(_ body: (EditPreview) async throws -> Void) async throws {
        let file = try await Clips.url(for: TestVideo(size: CGSize(width: 320, height: 180), frameCount: 60))
        defer { try? FileManager.default.removeItem(at: file) }
        let preview = EditPreview(file: file, details: try await VideoFile.details(of: file), startsPlaying: true)
        let window = VisibleWindow(size: CGSize(width: 320, height: 180))
        window.contentView = preview.view
        defer { preview.stop(); window.close() }
        try await body(preview)
    }

    private func isFreed(_ preview: EditPreview) -> Bool {
        preview.view.subviews.isEmpty && preview.filmstrip.isEmpty && preview.time == 0
    }

    /// The order in which SwiftUI calls them when a window opens with a video.
    @Test func thePageBeforeCannotStopIt() async throws {
        let first = UUID(), second = UUID()
        try await withPreview { preview in
            preview.appear(on: first, with: edit)
            preview.appear(on: second, with: edit)
            preview.disappear(from: first)
            try await eventually("It plays on the second page") { preview.time > 0 }
            await preview.loadFilmstrip(count: 4)

            preview.disappear(from: second)
            #expect(isFreed(preview), "Nobody sees it any more")
        }
    }

    /// Also if the first page goes when the video is playing already.
    @Test func itGoesOnWithoutInterruption() async throws {
        let first = UUID(), second = UUID()
        try await withPreview { preview in
            preview.appear(on: first, with: edit)
            try await eventually("It plays") { preview.time > 0 }
            await preview.loadFilmstrip(count: 4)
            let player = try #require(preview.view.subviews.first)
            preview.appear(on: second, with: edit)
            preview.disappear(from: first)
            #expect(preview.view.subviews == [player] && preview.filmstrip.count == 4)

            preview.disappear(from: second)
            #expect(isFreed(preview))
        }
    }

    /// SwiftUI keeps the page of a closed window, and shows the same one again.
    @Test func thePageCanComeBack() async throws {
        let page = UUID()
        try await withPreview { preview in
            for _ in 0..<2 {
                preview.appear(on: page, with: edit)
                try await eventually("It plays") { preview.time > 0 }
                preview.disappear(from: page)
                #expect(isFreed(preview))
            }
        }
    }
}
