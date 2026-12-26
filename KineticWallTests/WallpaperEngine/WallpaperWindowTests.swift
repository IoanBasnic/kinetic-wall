import AppKit
import Testing
@testable import KineticWall

extension OnScreen {
    @MainActor
    struct WallpaperWindowTests {
        private let window = WallpaperWindow(frame: CGRect(x: 0, y: 0, width: 32, height: 20))

        /// What the window server says about the windows on screen.
        private var windowsOnScreen: [[CFString: Any]] {
            CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
        }

        /// The window's layer according to the window server, or nil while it isn't on screen.
        private var layerOnScreen: Int? {
            windowsOnScreen.first { $0[kCGWindowNumber] as? Int == window.windowNumber }?[kCGWindowLayer] as? Int
        }

        @Test func sitsBelowTheDesktopIcons() async throws {
            window.orderFrontRegardless()
            defer { window.close() }
            try await eventually("The window is on screen") { layerOnScreen != nil }
            let layer = try #require(layerOnScreen)
            #expect(layer == Int(CGWindowLevelForKey(.desktopWindow)))
            #expect(layer < Int(CGWindowLevelForKey(.desktopIconWindow)))
        }

        /// Asks macOS which window a click would reach, below the window that holds the desktop icons.
        @Test func clicksPassThrough() async throws {
            window.orderFrontRegardless()
            defer { window.close() }
            try await eventually("The window is on screen") { layerOnScreen != nil }
            let icons = try #require(windowsOnScreen.first {
                $0[kCGWindowLayer] as? Int == Int(CGWindowLevelForKey(.desktopIconWindow))
            }?[kCGWindowNumber] as? Int)
            func clickReachesWallpaper() -> Bool {
                NSWindow.windowNumber(at: CGPoint(x: 16, y: 10), belowWindowWithWindowNumber: icons) == window.windowNumber
            }

            #expect(!clickReachesWallpaper())
            // Without the setting the click must arrive, or the check above proves nothing.
            window.ignoresMouseEvents = false
            try await eventually("The click reaches the window") { clickReachesWallpaper() }
        }

        /// Uses a frame that no other window is likely to have.
        @Test(.enabled(if: OnScreen.isVisible, "The Mac must be awake and unlocked"))
        func onlyNormalWindowsCountAsCovering() async throws {
            let frame = CGRect(x: 13, y: 17, width: 41, height: 29)
            let normal = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            normal.isReleasedWhenClosed = false
            window.setFrame(frame, display: false)
            window.orderFrontRegardless()
            defer { window.close(); normal.close() }
            let coverage = Coverage()
            try await eventually("The wallpaper is on screen") { layerOnScreen != nil }
            #expect(!coverage.openWindows().contains(frame), "A wallpaper doesn't cover itself")

            normal.orderFrontRegardless()
            try await eventually("The normal window is found, in the right place") { coverage.openWindows().contains(frame) }
            normal.orderOut(nil)
            try await eventually("It no longer counts once hidden") { !coverage.openWindows().contains(frame) }
        }

        @Test func coversTheMenuBarAndStaysOnEverySpace() throws {
            let screen = try #require(NSScreen.main)
            window.setFrame(screen.frame, display: false)
            #expect(window.frame == screen.frame)
            #expect(window.collectionBehavior == [.canJoinAllSpaces, .stationary, .ignoresCycle])
        }

        @Test func neverTakesFocusOrHidesWithTheApp() {
            #expect(!window.canBecomeKey)
            #expect(!window.canBecomeMain)
            #expect(!window.canHide)
        }
    }
}
