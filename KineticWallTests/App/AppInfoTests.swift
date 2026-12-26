import Foundation
import Testing
@testable import KineticWall

struct AppInfoTests {
    /// The name lives in `AppInfo` and in the project settings. Renaming the app means changing both.
    @Test func nameMatchesTheBuiltApp() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String == AppInfo.name)
    }

    /// No test has a disk image at hand. That case was checked with a real one.
    @Test(arguments: [
        ("/Applications", false), ("/private/var/folders/x/AppTranslocation/1234/d/KineticWall.app", true), ("/nowhere/KineticWall.app", false),
    ])
    func noticesWhenItRunsFromADiskImage(path: String, expected: Bool) {
        #expect(AppInfo.isOnDiskImage(URL(filePath: path, directoryHint: .isDirectory)) == expected)
    }

    @Test func thisCopyIsNotOnADiskImage() {
        #expect(!AppInfo.isOnDiskImage())
    }

    @Test func supportFolderIsInApplicationSupport() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        #expect(AppInfo.supportFolder.path(percentEncoded: false)
            == "\(home)Library/Application Support/\(AppInfo.name)/")
    }
}
