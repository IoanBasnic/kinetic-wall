import AppKit
import SwiftUI
import Testing
@testable import KineticWall

/// Reads and uses the filter menus without opening them.
@MainActor
struct FilterBarTests {
    @MainActor
    private final class Choice { var style: WallpaperStyle? }

    private func menu(for choice: Choice) throws -> NSMenu {
        let selection = Binding(get: { choice.style }, set: { choice.style = $0 })
        let menu = NSHostingMenu(rootView: TraitMenu(
            name: "Style", any: "Any Style", options: WallpaperStyle.allCases, title: \.title, selection: selection
        ))
        menu.update()
        let options = try #require(menu.items.first?.submenu)
        options.update()
        return options
    }

    private func checked(in menu: NSMenu) -> [String] { menu.items.filter { $0.state == .on }.map(\.title) }

    @Test func offersEveryStyleAndNone() throws {
        let titles = try menu(for: Choice()).items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(titles.contains("Any Style"))
        #expect(WallpaperStyle.allCases.allSatisfy { titles.contains($0.title) })
    }

    @Test func aStyleCanBeChosenAndClearedAgain() throws {
        let choice = Choice()
        #expect(checked(in: try menu(for: choice)) == ["Any Style"])
        var menu = try menu(for: choice)
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Space"))
        #expect(choice.style == .space)

        menu = try self.menu(for: choice)
        #expect(checked(in: menu) == ["Space"])
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Any Style"))
        #expect(choice.style == nil)
    }
}
