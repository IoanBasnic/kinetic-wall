import AppKit
import Synchronization
import Testing
@testable import KineticWall

/// Contains every test that opens wallpaper windows. They run one at a time, because they
/// count windows and measure timing.
@Suite(.serialized)
@MainActor
struct OnScreen {
    /// The wallpaper windows that are open right now.
    ///
    /// Closed windows are left out. They can outlive a test, because the test process
    /// frees some objects only when the whole run ends.
    static var wallpaperWindows: [WallpaperWindow] {
        NSApp.windows.compactMap { $0 as? WallpaperWindow }.filter(\.isVisible)
    }

    /// Whether windows really appear. A locked Mac hides them, and a sleeping display shows no frames.
    nonisolated static var isVisible: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let isLocked = session?["CGSSessionScreenIsLocked"] as? Bool ?? false
        return CGDisplayIsAsleep(CGMainDisplayID()) == 0 && !isLocked
    }
}

/// Waits until `condition` holds and records a failure if that takes too long.
///
/// Counts its turns instead of looking at the clock. When all tests start at the same time, the main thread can be busy
/// for many seconds, and that is not the fault of what is being waited for.
@MainActor
func eventually(
    _ expectation: Comment,
    within timeout: Duration = .seconds(5),
    sourceLocation: SourceLocation = #_sourceLocation,
    condition: () -> Bool
) async throws {
    let pause = Duration.milliseconds(5)
    var patience = Int(timeout / pause)
    while !condition() {
        try #require(patience > 0, expectation, sourceLocation: sourceLocation)
        patience -= 1
        try await Task.sleep(for: pause)
    }
}

/// Settings that start out empty and exist only in memory. Tests must not touch the settings of the
/// real app or leave files behind.
final class TemporaryDefaults: UserDefaults {
    private let values = Mutex<[String: String]>([:])

    override func string(forKey key: String) -> String? { values.withLock { $0[key] } }
    override func bool(forKey key: String) -> Bool { string(forKey: key) == "true" }
    override func set(_ value: Any?, forKey key: String) {
        let text = value as? String
        values.withLock { $0[key] = text }
    }
    override func set(_ value: Bool, forKey key: String) { set("\(value)", forKey: key) }
}

/// Test clips, written once per test run.
enum Clips {
    /// Small and short: thirty frames in one second.
    static let small = TestVideo(size: CGSize(width: 640, height: 360), frameCount: 30)

    static func url(for clip: TestVideo) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString).mov")
        try await clip.write(to: url)
        return url
    }
}
