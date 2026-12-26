import CoreGraphics
import CoreMedia
import Foundation
import Testing
@testable import KineticWall

/// From a video of the user to a wallpaper in the library.
@MainActor
struct VideoEditorTests {
    private let temporary: TemporaryLibrary
    private var library: Library { temporary.library }

    init() throws { temporary = try TemporaryLibrary() }

    private func editor(_ name: String = "my_holiday.mov", _ change: (inout TestVideo) -> Void = { _ in }) async throws -> VideoEditor {
        let file = try await temporary.clip(name, change)
        return VideoEditor(file: file, details: try await VideoFile.details(of: file), aspectRatio: nil)
    }

    /// How bright a picture is, from 0 to 1.
    private func brightness(of image: CGImage) -> Double {
        let color = DominantColor(of: image)
        return (color.red + color.green + color.blue) / 3
    }

    @Test func startsWithTheWholeVideoAndItsName() async throws {
        let editor = try await editor()
        #expect(editor.title == "my holiday" && editor.creator == "")
        #expect(editor.edit == VideoEdit(start: 0, end: 0.5))
        #expect(editor.size == CGSize(width: 320, height: 180))

        let long = VideoFile.Details(width: 1920, height: 1080, duration: 300, frameRate: 30, frameDuration: .init(value: 1, timescale: 30), creator: "Ana")
        let other = VideoEditor(file: URL(filePath: "/long.mov"), details: long, aspectRatio: 1.6)
        #expect(other.edit.end == 30 && other.creator == "Ana" && other.edit.aspectRatio == 1.6)
    }

    @Test func startAndLoopPointMoveByWholeFrames() async throws {
        let editor = try await editor { $0.frameCount = 90 }
        editor.move(.start, to: 0.51)
        editor.move(.end, to: 2.02)
        #expect(editor.edit.start == 0.5 && editor.edit.end == 61.0 / 30)
        editor.move(.start, byFrames: -1)
        editor.move(.end, byFrames: 2)
        #expect(editor.edit.start == 14.0 / 30 && editor.edit.end == 63.0 / 30)
        #expect(abs(editor.frameTime(at: .start) - 14.5 / 30) < 1e-9 && abs(editor.frameTime(at: .end) - 62.5 / 30) < 1e-9, "The first and the last frame")
        editor.moveBoth(toStart: 1.01)
        #expect(editor.edit.start == 1 && abs(editor.edit.end - (1 + 49.0 / 30)) < 1e-9)
        editor.move(.end, to: 99)
        #expect(editor.edit.end == 3)
    }

    @Test func findingTheLoopPoint() async throws {
        let editor = try await editor { $0.frameCount = 120; $0.pattern = .wave(period: 50) }
        editor.edit.setEnd(3, total: 4)
        await editor.findLoopPoint()
        #expect(editor.edit.end == 100.0 / 30 && editor.loopSearch == .seamless)
        editor.move(.end, byFrames: 1)
        #expect(editor.loopSearch == nil, "The result belongs to the old loop point")

        try FileManager.default.removeItem(at: editor.file)
        await editor.findLoopPoint()
        #expect(editor.problem?.contains("can’t be found") == true && editor.loopSearch == nil)
    }

    @Test func theThumbnailStaysInsideOfTheWallpaper() async throws {
        let editor = try await editor { $0.frameCount = 90 }
        #expect(abs(editor.thumbnailMoment - 0.3) < 1e-9, "Not chosen yet")
        editor.thumbnailTime = 2.5
        #expect(editor.thumbnailMoment == 2.5)
        editor.edit.setEnd(1, total: 3)
        #expect(editor.thumbnailMoment == 0.95)
    }

    @Test func theResultIsDescribed() async throws {
        let editor = try await editor { $0.size = CGSize(width: 1280, height: 720); $0.frameCount = 90 }
        editor.edit.aspectRatio = 1
        editor.edit.setSpeed(0.5, total: 3)
        #expect(editor.resultText == "720 × 720 pixels, 0:06, 15 frames per second")
    }

    @Test func savingAddsAFinishedWallpaper() async throws {
        let editor = try await editor { $0.frameCount = 60 }
        editor.edit.setEnd(1, total: 2)
        editor.edit.aspectRatio = 1
        (editor.title, editor.creator, editor.style, editor.mood) = ("Beach: day 1/2", "Me", .nature, .calm)
        let wallpaper = try #require(await editor.save(to: library))

        #expect(wallpaper.title == "Beach: day 1/2" && wallpaper.creator == "Me")
        #expect(wallpaper.style == .nature && wallpaper.mood == .calm && wallpaper.color == .blue)
        #expect(wallpaper.width == 180 && wallpaper.height == 180 && wallpaper.duration == 1 && wallpaper.frameRate == 30)
        #expect(wallpaper.fileName == "Beach- day 1-2.mov")
        #expect(temporary.titles == ["Beach: day 1/2"] && library.problems.isEmpty)
        #expect(editor.progress == nil && editor.problem == nil)
        #expect(FileManager.default.fileExists(atPath: editor.file.path(percentEncoded: false)), "The original stays")

        try temporary.restart()
        #expect(try temporary.wallpaper("Beach: day 1/2").mood == .calm)
    }

    /// The clip gets brighter from frame to frame, so the thumbnail tells where it was taken.
    @Test func theThumbnailIsTakenWhereTheUserWantsIt() async throws {
        let editor = try await editor { $0.frameCount = 61; $0.pattern = .brightness }
        editor.thumbnailTime = 1.5
        let chosen = try #require(await editor.save(to: library)), file = library.file(of: chosen)
        #expect(abs(brightness(of: try #require(await library.thumbnails.image(of: chosen.id, from: file))) - 0.75) < 0.03)

        library.clearCache()
        #expect(abs(brightness(of: try #require(await library.thumbnails.image(of: chosen.id, from: file))) - 0.75) < 0.03, "Also when it is made again")

        editor.thumbnailTime = nil
        let automatic = try #require(await editor.save(to: library))
        #expect(brightness(of: try #require(await library.thumbnails.image(of: automatic.id, from: library.file(of: automatic)))) < 0.4)
    }

    /// A video made here can also be recovered without the database.
    @Test func theFileKnowsItsCreatorAndThumbnail() async throws {
        let editor = try await editor { $0.frameCount = 61; $0.pattern = .brightness }
        (editor.title, editor.creator, editor.thumbnailTime) = ("Sunrise", "Ana", 1.8)
        _ = try #require(await editor.save(to: library))
        try temporary.restart(withoutDatabase: true)
        library.clearCache()
        #expect(await library.recoverWallpapers())
        let found = try temporary.wallpaper("Sunrise")
        #expect(found.creator == "Ana")
        #expect(abs((found.red + found.green + found.blue) / 3 - 0.9) < 0.03)
    }

    @Test func cancellingLeavesTheLibraryAlone() async throws {
        let editor = try await editor { $0.frameCount = 200 }
        let saving = Task { await editor.save(to: library) == nil }
        try await eventually("It is under way") { editor.progress ?? 0 > 0 }
        editor.cancelSaving()
        #expect(await saving.value)
        #expect(library.count == 0 && library.problems.isEmpty)
        #expect(editor.progress == nil && editor.problem == nil, "Cancelling is not a problem")

        #expect(await editor.save(to: library) != nil, "It can be started again")
    }

    @Test func aMissingOriginalIsReported() async throws {
        let editor = try await editor()
        try FileManager.default.removeItem(at: editor.file)
        #expect(await editor.save(to: library) == nil)
        #expect(editor.problem?.contains("“my_holiday.mov” can’t be found") == true)
        editor.dismissProblem()
        #expect(editor.problem == nil)
    }

    @Test(arguments: [
        ("Ocean", "Ocean.mov"), ("  a/b:c\\d ", "a-b-c-d.mov"), ("", "Wallpaper.mov"), ("...", "Wallpaper.mov"),
        ("Zeile\neins", "Zeile-eins.mov"), (String(repeating: "x", count: 300), String(repeating: "x", count: 80) + ".mov"),
    ])
    func fileNamesAreSafe(title: String, name: String) {
        #expect(VideoEditor.fileName(for: title) == name)
    }
}
