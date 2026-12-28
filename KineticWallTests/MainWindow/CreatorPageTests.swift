import AppKit
import SwiftUI
import Testing
@testable import KineticWall

extension OnScreen {
    /// The page in a real window, below all others.
    @MainActor
    struct CreatorPageTests {
        /// Whether everything that takes up memory is gone. While the pointer rests on the page and another app
        /// is active, SwiftUI's menus hold on to the editor itself, which is tiny.
        private func isFreed(_ editor: VideoEditor?) -> Bool {
            guard let preview = editor?.preview else { return true }
            return preview.view.subviews.isEmpty && preview.filmstrip.isEmpty
        }

        /// A video that nobody edits anymore must not stay in memory for as long as the app runs.
        @Test func closingAVideoFreesIt() async throws {
            let display = Display.pretend("A", slot: 0), mac = try PretendMac(displays: [display])
            let navigation = Navigation(defaults: TemporaryDefaults())
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.ignoresMouseEvents = true
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
            window.contentView = NSHostingView(rootView: CreatorPage().environment(navigation).desktop(mac.desktop))
            window.orderFrontRegardless()
            defer { window.close() }

            await navigation.edit(try await mac.temporary.clip("one.mov"), for: display)
            try await eventually("The page shows the video") {
                navigation.editor?.preview.view.window === window && navigation.editor?.preview.filmstrip.isEmpty == false
            }
            weak let first = navigation.editor
            await navigation.edit(try await mac.temporary.clip("two.mov"), for: display)
            try await eventually("The page shows the next video") { navigation.editor?.preview.view.window === window }
            try await eventually("The first one is freed") { isFreed(first) }

            weak let second = navigation.editor
            navigation.editor = nil
            try await eventually("The second one is freed") { isFreed(second) }
        }
    }
}

/// The page in the real main window, which stays away from the screen.
@MainActor
struct CreatorInMainWindowTests {
    /// SwiftUI then makes the page twice. The first one disappears after the second one has appeared, and once took the
    /// preview along.
    @Test func theWindowCanOpenWithAVideo() async throws {
        let mac = try PretendMac(displays: [.pretend("A", slot: 0)]), navigation = Navigation(defaults: TemporaryDefaults())
        let connections = Connections(defaults: TemporaryDefaults(), keychain: PretendKeychain().keychain, web: PretendWeb { _ in .init() }.web)
        await navigation.edit(try await mac.temporary.clip("one.mov"), for: nil)
        let preview = try #require(navigation.editor?.preview)
        // With “Reduce motion”, it would wait for the user.
        if !preview.isPlaying { preview.togglePlayback() }

        let window = VisibleWindow(size: CGSize(width: 1100, height: 720), styleMask: [.titled, .closable, .resizable, .fullSizeContentView])
        window.contentViewController = NSHostingController(rootView: MainWindow()
            .environment(navigation)
            .environment(connections)
            .environment(Downloads(library: mac.temporary.library, connections: connections))
            .environment(LockScreen.pretend())
            .desktop(mac.desktop))
        defer { window.contentViewController = nil }
        window.layoutIfNeeded()
        try await eventually("The page shows the video and its pictures") { preview.time > 0 && !preview.filmstrip.isEmpty }
        #expect(preview.view.window === window)

        navigation.page = .library
        try await eventually("Everything is freed with the page") { preview.view.subviews.isEmpty && preview.filmstrip.isEmpty }
    }
}
