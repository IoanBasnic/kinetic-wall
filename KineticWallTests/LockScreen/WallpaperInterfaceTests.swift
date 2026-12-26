import Foundation
import Testing
@testable import KineticWall

/// Fails when an update of macOS has changed the private interface. The app then turns the Lock Screen off by itself.
@MainActor
struct WallpaperInterfaceTests {
    @Test func thisMacOSFits() {
        #expect(WallpaperInterface.differences() == [])
    }

    @Test func aMissingAnswerIsNoticed() throws {
        let questions = try #require(WallpaperInterface.questions())
        let all = WallpaperInterface.unanswered(by: NSObject.self, in: questions)
        #expect(all.count >= 21 && all.contains("acquireWithId:request:reply:"))
        #expect(WallpaperInterface.differences(handler: NSObject.self).count == all.count)
    }

    @Test func anAnswerWithAnotherShapeIsNoticed() throws {
        let questions = try #require(WallpaperInterface.questions())
        let unanswered = WallpaperInterface.unanswered(by: WrongHandler.self, in: questions)
        #expect(unanswered.contains("updateWithId:request:reply:"), "It has the right name, but can't reply")
    }

    @Test(arguments: [25, 28]) func anUnknownVersionIsRefused(version: Int) {
        #expect(WallpaperInterface.differences(version: version) == ["macOS \(version)"])
    }

    @Test func applesClassesCheckOurDescriptions() {
        #expect(PrivateObject.make("WallpaperIDXPC", entry: "WallpaperID", .object(["id": .text(UUID().uuidString)])) != nil)
        #expect(PrivateObject.make("WallpaperIDXPC", entry: "WallpaperID", .object(["id": .text("no identifier")])) == nil)
        #expect(PrivateObject.make("WallpaperIDXPC", entry: "WallpaperID", .object([:])) == nil)
        #expect(PrivateObject.make("NoSuchClass", entry: "WallpaperID", .object([:])) == nil)
    }

    @Test func theObstacleIsPlainForTheUser() throws {
        #expect(WallpaperExtension.obstacle([]) == nil)
        let text = try #require(WallpaperExtension.obstacle(["question x", "surface number"]))
        #expect(text.contains("macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion).") && !text.contains("question x"))
    }
}

private final class WrongHandler: NSObject {
    @objc(updateWithId:request:reply:) func update(_ id: NSObject?, _ request: NSObject?, reply: Int) {}
}
