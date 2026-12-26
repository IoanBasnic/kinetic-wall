import CoreGraphics
import Foundation
import Testing
@testable import KineticWall

@MainActor
struct LockScreenContentTests {
    private let folder = LockScreenFolder(url: .temporaryDirectory.appending(path: "KineticWallTests-\(UUID().uuidString)"))

    @Test func survivesTheWayFromTheAppToTheExtension() throws {
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.url) }
        let content = LockScreenContent(
            shared: .init(still: "a.heic", video: "a.mov"), displays: ["left": .init(still: "b.heic")],
            isPausedByUser: true, onBattery: .pause
        )
        #expect(try folder.read() == nil, "Nothing is prepared yet")
        try folder.write(content)
        #expect(try folder.read() == content)
        #expect(content.items == [.init(still: "a.heic", video: "a.mov"), .init(still: "b.heic")])
    }

    @Test func aListOfAnotherVersionIsRefused() throws {
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.url) }
        try Data(#"{"version": 3, "something": "else"}"#.utf8).write(to: folder.file(LockScreenFolder.listName))
        #expect(throws: LockScreenFolder.Problem.unknownVersion(3)) { try folder.read() }
    }

    @Test func aDisplayGetsItsOwnWallpaperOrTheSharedOne() throws {
        let display = CGMainDisplayID(), names = LockScreenContent.identifiers(of: display)
        let own = LockScreenContent.Item(still: "own"), shared = LockScreenContent.Item(still: "shared")
        #expect(LockScreenContent(shared: shared).item(for: display) == shared)
        #expect(LockScreenContent(shared: shared).item(for: nil) == shared)
        for name in names { #expect(LockScreenContent(shared: shared, displays: [name: own]).item(for: display) == own) }
        #expect(LockScreenContent(displays: ["another": own]).item(for: display) == nil)
        // The app has to use the same names.
        #expect(Display.connected().allSatisfy { $0.frame.origin != .zero || names.contains($0.id.rawValue) })
    }

    /// The extension may only read the folder that is in its permissions. The app has to write into the same one.
    @Test func appAndExtensionMeanTheSameFolder() throws {
        let url = Bundle.main.bundleURL.appending(path: "Contents/Extensions/KineticWallLockScreen.appex")
        let bundle = try #require(Bundle(url: url)), folder = try #require(LockScreenFolder.standard(of: bundle))
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        let path = String(folder.url.path(percentEncoded: false).dropFirst(home.count))

        var code: SecStaticCode?, info: CFDictionary?
        #expect(SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess)
        SecCodeCopySigningInformation(try #require(code), SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        let permissions = try #require((info as? [String: Any])?[kSecCodeInfoEntitlementsDict as String] as? [String: Any])
        #expect(permissions["com.apple.security.app-sandbox"] as? Bool == true)
        #expect(permissions["com.apple.security.temporary-exception.files.home-relative-path.read-only"] as? [String] == ["/" + path])
        #expect(bundle.bundleIdentifier == (Bundle.main.bundleIdentifier ?? "") + ".LockScreen")
    }

    @Test func aSignalArrives() async throws {
        let name = "test.kineticwall.\(UUID().uuidString)"
        var signals = 0
        LockScreenSignal.observe(as: name) { signals += 1 }
        LockScreenSignal.send(to: "test.kineticwall.another")
        LockScreenSignal.send(to: name)
        try await eventually("The signal arrives") { signals == 1 }
    }
}
