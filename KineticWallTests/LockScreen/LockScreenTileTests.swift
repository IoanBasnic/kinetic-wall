import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import KineticWall

@MainActor
struct LockScreenTileTests {
    private let folder = URL.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    private func file(_ name: String, daysOld days: Double = 0) throws -> URL {
        let file = folder.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: file)
        try FileManager.default.setAttributes([.creationDate: Date.now.addingTimeInterval(-days * 24 * 60 * 60)], ofItemAtPath: file.path)
        return file
    }

    @Test func thePictureIsSmallAndNamedAfterTheWallpaper() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = try #require(LockScreenPicture.placeholder()?.image)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let still = folder.appending(path: "ocean.heic")
        let target = try #require(CGImageDestinationCreateWithURL(still as CFURL, "public.heic" as CFString, 1, nil))
        CGImageDestinationAddImage(target, image, nil)
        try #require(CGImageDestinationFinalize(target))

        let picture = try #require(LockScreenTile.smallPicture(of: still, in: folder))
        #expect(picture.lastPathComponent == "tile-ocean.png")
        let source = try #require(CGImageSourceCreateWithURL(picture as CFURL, nil))
        #expect(CGImageSourceCreateImageAtIndex(source, 0, nil)?.width == 640)
    }

    @Test func oldPicturesAreRemovedAfterADay() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = try file("tile-old.png", daysOld: 2), recent = try file("tile-recent.png"), other = try file("other.png", daysOld: 2)
        let picture = try #require(LockScreenTile.smallPicture(of: nil, in: folder))
        let left = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        #expect(left == Set([picture, recent, other].map(\.lastPathComponent)) && !left.contains(old.lastPathComponent))
    }

    /// If a name in Apple's classes changes, this fails before the user sees an empty page.
    @Test func theTileFitsThisMacOS() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let picture = try #require(LockScreenTile.smallPicture(of: nil, in: folder))
        #expect(LockScreenTile.make(provider: "test", picture: picture) != nil)
    }
}
