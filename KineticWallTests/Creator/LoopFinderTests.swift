import Foundation
import Testing
@testable import KineticWall

struct LoopFinderTests {
    /// Looks for the best end in a clip that is written for this.
    private func match(_ pattern: TestVideo.Pattern, frames: Int = 180, start: Int, end: Int, radius: Double = 1) async throws -> (frame: Int, isSeamless: Bool)? {
        let clip = TestVideo(size: CGSize(width: 320, height: 180), frameCount: frames, pattern: pattern)
        let file = try await Clips.url(for: clip)
        defer { try? FileManager.default.removeItem(at: file) }
        let edit = VideoEdit(start: Double(start) / 30, end: Double(end) / 30)
        let match = try await LoopFinder.bestEnd(for: edit, of: file, details: try await VideoFile.details(of: file), radius: radius)
        return match.map { (Int(($0.end * 30).rounded()), $0.isSeamless) }
    }

    /// The wave is as bright at frame 5 as at frame 15, but there it is already getting darker.
    @Test func theMovementHasToFitAsWell() async throws {
        let found = try #require(try await match(.wave(period: 40), start: 5, end: 95))
        #expect(found.frame == 85)
        #expect(found.isSeamless)
    }

    @Test func theNearestOfSeveralGoodMomentsIsChosen() async throws {
        #expect(try await match(.wave(period: 24), start: 0, end: 100, radius: 2)?.frame == 96)
        #expect(try await match(.wave(period: 24), start: 0, end: 110, radius: 2)?.frame == 120)
    }

    /// Something that only gets brighter never looks like its start again.
    @Test func withoutAGoodMomentItSaysSo() async throws {
        let found = try #require(try await match(.brightness, start: 0, end: 150))
        #expect(!found.isSeamless)
        #expect(found.frame == 120, "The least bad one within a second")
    }

    @Test func nothingIsFoundPastTheEnd() async throws {
        let found = try #require(try await match(.wave(period: 50), frames: 120, start: 0, end: 120))
        #expect(found.frame == 100)
        #expect(try await match(.brightness, frames: 8, start: 0, end: 8) == nil, "Too short to compare")
    }
}
