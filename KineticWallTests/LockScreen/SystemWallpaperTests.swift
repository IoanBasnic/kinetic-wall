import Foundation
import Testing
@testable import KineticWall

@MainActor
struct SystemWallpaperTests {
    private let left = Display.pretend("left", slot: 0), right = Display.pretend("right", slot: 1)
    private func picture(_ name: String) -> SystemWallpaper.Picture { .init(path: "/\(name).heic", scaling: 1, allowsClipping: false) }

    /// What is connected, and the pictures that were chosen.
    private final class Desk {
        var displays: [Display]
        var shown: [String: String] = [:]
        init(displays: [Display]) { self.displays = displays }
    }

    @Test func bringsBackAPictureForEachDisplay() {
        let defaults = TemporaryDefaults()
        let desk = Desk(displays: [left, right])
        let wallpaper = SystemWallpaper(defaults: defaults, service: .init(
            displays: { desk.displays }, showsStillPictures: { true }, picture: { self.picture($0.id.rawValue) },
            set: { desk.shown[$1.id.rawValue] = $0.path }
        ))
        #expect(wallpaper.restore() == .onlyByHand, "Nothing was noted")
        wallpaper.remember()
        let new = Display.pretend("new", slot: 2)
        desk.displays = [left, new]
        #expect(wallpaper.restore() == .restored)
        #expect(desk.shown["left"] == "/left.heic" && desk.shown["new"] != nil && desk.shown["right"] == nil)
    }

    @Test func aPictureThatIsGoneHasToBeReplacedByHand() {
        let wallpaper = SystemWallpaper(defaults: TemporaryDefaults(), service: .init(
            displays: { [self.left] }, showsStillPictures: { true }, picture: { _ in self.picture("a") }, set: { _, _ in throw CocoaError(.fileNoSuchFile) }
        ))
        wallpaper.remember()
        #expect(wallpaper.restore() == .onlyByHand)
    }

    /// As macOS 27.3.1 writes them, reduced to what matters.
    @Test(arguments: [
        (["com.apple.wallpaper.choice.image"], true), (["com.apple.wallpaper.choice.aerials"], false),
        (["com.apple.wallpaper.choice.image", "com.apple.wallpaper.choice.aerials"], false), ([], false),
    ]) func tellsStillPicturesFromMovingOnes(providers: [String], isStill: Bool) throws {
        func entry(_ provider: String) -> [String: Any] {
            func part(_ provider: String) -> [String: Any] { ["Content": ["Choices": [["Provider": provider, "Files": [Any](), "Configuration": Data()]]]] }
            return ["Type": "individual", "Desktop": part(provider), "Idle": part("com.example.saver")]
        }
        let list: [String: Any] = ["Spaces": Dictionary(uniqueKeysWithValues: providers.enumerated().map { ("\($0)", ["Default": entry($1)]) }), "Displays": [String: Any]()]
        let file = URL.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString).plist")
        try PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(SystemWallpaper.showsStillPictures(file) == isStill)
        #expect(!SystemWallpaper.showsStillPictures(file.appendingPathExtension("missing")))
    }

    @Test func findsOutWhetherOursIsChosen() throws {
        let file = URL.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString).plist")
        let provider = WallpaperExtension(identifier: "test.kineticwall.LockScreen", folder: nil, choices: file)
        #expect(!provider.isChosen, "There is no list")
        for (name, isChosen) in [("com.apple.wallpaper.choice.image", false), ("test.kineticwall.LockScreen", true)] {
            try PropertyListSerialization.data(fromPropertyList: ["Desktop": ["Provider": name]], format: .binary, options: 0).write(to: file)
            #expect(provider.isChosen == isChosen)
        }
        try FileManager.default.removeItem(at: file)
    }

    @Test func noticesWhenMacOSReplacesItsFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let choices = folder.appending(path: "Index.plist")
        var changes = 0
        let watcher = WallpaperExtension(identifier: "x", folder: nil, choices: choices).watchChoice { changes += 1 }
        #expect(watcher != nil && changes == 0)
        for text in ["one", "two"] {
            let before = changes
            try Data(text.utf8).write(to: choices, options: .atomic)
            try await eventually("A change") { changes > before }
        }
        #expect(WallpaperExtension(identifier: "x", folder: nil, choices: URL(filePath: "/nowhere/Index.plist")).watchChoice {} == nil)
    }

    @Test func showsAndClears() async throws {
        let root = URL.temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appending(path: UUID().uuidString), video = library.appending(path: "a.mov")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try await Clips.small.write(to: video)
        let folder = LockScreenFolder(url: root.appending(path: "LockScreen", directoryHint: .isDirectory))
        let provider = WallpaperExtension(identifier: "test.kineticwall.\(UUID().uuidString)", folder: folder, choices: root)
        try await provider.show(LockScreenWish(wallpapers: PerDisplay(shared: video)))
        let item = try #require(try folder.read()?.shared)
        #expect(FileManager.default.fileExists(atPath: folder.file(item.still).path) && item.video != nil)
        try provider.clear()
        #expect(!FileManager.default.fileExists(atPath: folder.url.path) && FileManager.default.fileExists(atPath: video.path))
        try provider.clear()
    }
}
