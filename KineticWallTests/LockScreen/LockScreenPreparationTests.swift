import AVFoundation
import Foundation
import ImageIO
import Testing
@testable import KineticWall

@MainActor
struct LockScreenPreparationTests {
    private let root = URL.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var preparation: LockScreenPreparation {
        LockScreenPreparation(folder: LockScreenFolder(url: root.appending(path: "LockScreen")), displaySize: CGSize(width: 640, height: 400))
    }
    private var prepared: Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: preparation.folder.url.path(percentEncoded: false))) ?? [])
    }

    /// Puts a file where the library would: into a folder that is named after the wallpaper.
    private func library(_ id: UUID, _ name: String, _ write: (URL) async throws -> Void) async throws -> URL {
        let folder = root.appending(path: "Videos/\(id.uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: name)
        try await write(file)
        return file
    }

    @Test func aVideoGetsAStillPictureAndACopy() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID(), clip = Clips.small, file = try await library(id, "My Clip.MOV", clip.write)
        let content = try await preparation.prepare(LockScreenWish(wallpapers: PerDisplay(shared: file), isPausedByUser: true, onBattery: .pause))
        #expect(content == LockScreenContent(shared: .init(still: "\(id).heic", video: "\(id).mov"), isPausedByUser: true, onBattery: .pause))
        #expect(prepared == ["\(id).heic", "\(id).mov"], "No unfinished files stay behind")
        #expect(FileManager.default.contentsEqual(atPath: file.path, andPath: preparation.folder.file("\(id).mov").path))

        // The still picture is the first frame, so the change to the video can't be seen.
        let picture = try await LockScreenPicture.load(preparation.folder.file("\(id).heic"))
        #expect(picture.size == clip.size)
        let pixels = try #require(picture.sample()?.imageBuffer)
        #expect(clip.frameNumber(in: pixels) == 0)
    }

    @Test func aSceneIsDrawnInTheSizeOfTheDisplay() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID(), file = try await library(id, "rain.scene") { _ = try WallpaperScene.rain.write(to: $0.deletingLastPathComponent()) }
        let content = try await preparation.prepare(LockScreenWish(wallpapers: PerDisplay(shared: file)))
        #expect(content.shared == .init(still: "\(id)-640x400.heic"))
        #expect(try await LockScreenPicture.load(preparation.folder.file("\(id)-640x400.heic")).size == CGSize(width: 640, height: 400))
    }

    @Test func eachDisplayKeepsItsOwn() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let a = UUID(), b = UUID(), left = DisplayID(rawValue: "left")
        let first = try await library(a, "a.mov", Clips.small.write), second = try await library(b, "b.mp4", Clips.small.write)
        let content = try await preparation.prepare(LockScreenWish(wallpapers: PerDisplay(shared: first, own: [left: second])))
        #expect(content.shared?.video == "\(a).mov" && content.displays == ["left": .init(still: "\(b).heic", video: "\(b).mp4")])
    }

    @Test func whatIsPreparedStaysAndTheRestGoes() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let a = UUID(), b = UUID()
        let first = try await library(a, "a.mov", Clips.small.write), second = try await library(b, "b.mov", Clips.small.write)
        let before = try await preparation.prepare(LockScreenWish(wallpapers: PerDisplay(shared: first)))
        try preparation.folder.write(before)
        func changed() throws -> Date? { try preparation.folder.file("\(a).heic").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        let made = try changed()
        _ = try await preparation.prepare(LockScreenWish(wallpapers: PerDisplay(shared: first)))
        #expect(try changed() == made, "It is not made twice")

        let after = try await preparation.prepare(LockScreenWish(wallpapers: PerDisplay(shared: second)))
        try preparation.folder.write(after)
        preparation.removeUnused(keeping: after)
        #expect(prepared == ["content.json", "\(b).heic", "\(b).mov"])
    }

    @Test func aMissingFileDoesNotTakeTheOthersAway() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID(), file = try await library(id, "a.mov", Clips.small.write)
        let missing = root.appending(path: "Videos/\(UUID().uuidString)/gone.mov"), right = DisplayID(rawValue: "right")
        let content = try await preparation.prepare(LockScreenWish(wallpapers: PerDisplay(shared: file, own: [right: missing])))
        #expect(content.shared != nil && content.displays.isEmpty)
        await #expect(throws: VideoFile.Problem.missing(file: "gone.mov")) {
            try await preparation.prepare(LockScreenWish(wallpapers: PerDisplay(shared: missing)))
        }
        #expect(prepared.allSatisfy { !$0.hasPrefix("unfinished") })
    }

    @Test func withoutAWallpaperNothingIsPrepared() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(try await preparation.prepare(LockScreenWish()) == LockScreenContent())
    }
}
