import SwiftUI

/// A scrolling grid of wallpapers, in the library or not. The arrow keys move a selection through it.
///
/// The grid as a whole has the keyboard focus, not each tile. That keeps the tiles light, see `WallpaperTile`.
struct SelectableGrid<Item: Identifiable, Tile: View>: View {
    let wallpapers: [Item]
    let layout: GridLayout
    /// Whether Return opens the selection like the space bar. In a dialog, Return belongs to its main button.
    var opensWithReturn = true
    /// Called when other wallpapers become visible, with the numbers of the first and the last one.
    var onScroll: (_ before: Range<Int>, _ visible: Range<Int>) -> Void = { _, _ in }
    let open: (Item) -> Void
    /// Makes a tile. A click on it should call `open`.
    @ViewBuilder let tile: (_ wallpaper: Item, _ isSelected: Bool, _ open: @escaping () -> Void) -> Tile
    @FocusState private var hasFocus: Bool
    /// The identifier of a wallpaper. The wallpaper itself may be deleted in the meantime.
    @State private var selection: Item.ID?
    @State private var place = GridPlace<Item.ID>()

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVGrid(columns: layout.items, spacing: layout.lineSpacing) {
                    ForEach(wallpapers) { wallpaper in
                        tile(wallpaper, hasFocus && wallpaper.id == selection) {
                            // Coming back, the user finds the place again.
                            select(wallpaper)
                            open(wallpaper)
                        }
                    }
                }
                .padding(GridLayout.margin)
            }
            .onGeometryChange(for: Int.self) { [layout] in layout.columns(in: $0.size.width) } action: { place.columns = $0 }
            .onScrollGeometryChange(for: Range<Int>.self) { scroll in
                // Which wallpapers are visible, judging by how much of the grid is. Close enough to look ahead.
                let perPoint = Double(wallpapers.count) / max(scroll.contentSize.height, 1)
                let first = max(0, Int(scroll.visibleRect.minY * perPoint))
                return first..<max(first, Int((scroll.visibleRect.maxY * perPoint).rounded(.up)))
            } action: { before, now in
                place.visible = now
                onScroll(before, now)
            }
            .focusable(interactions: .edit)
            .focused($hasFocus)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .home, .end], phases: [.down, .repeat]) { press in
                guard let step = GridStep(press.key), press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
                move(step, scroller)
                return .handled
            }
            .onKeyPress(keys: opensWithReturn ? [.space, .return] : [.space]) { press in
                guard press.modifiers.isEmpty, let selectedIndex else { return .ignored }
                open(wallpapers[selectedIndex])
                return .handled
            }
            // Menu commands act on the wallpaper that is highlighted, if it is in the library.
            .focusedSceneValue(\.wallpaper, hasFocus && selection != nil ? selectedIndex.flatMap { wallpapers[$0] as? Wallpaper } : nil)
            // Back from the details, the arrow keys should work right away.
            .onAppear { if selection != nil { hasFocus = true } }
        }
    }

    /// Usually the selection is still where it was, and nothing has to be searched.
    private var selectedIndex: Int? {
        guard let id = place.selection else { return nil }
        if wallpapers.indices.contains(place.index), wallpapers[place.index].id == id { return place.index }
        return wallpapers.firstIndex { $0.id == id }
    }

    private func select(_ wallpaper: Item) {
        place.selection = wallpaper.id
        selection = wallpaper.id
    }

    private func move(_ step: GridStep, _ scroller: ScrollViewProxy) {
        // Without a selection, it begins where the user is looking.
        guard let next = step.next(
            from: selectedIndex, count: wallpapers.count, columns: place.columns, firstVisible: place.visible.lowerBound
        ) else { return }
        select(wallpapers[next])
        place.index = next
        scroller.scrollTo(wallpapers[next].id)
    }
}

/// What the keys need to know. It is an object, because nothing has to be drawn again when it changes, and
/// because SwiftUI keeps calling the handler of the first press while a key is held down.
private final class GridPlace<ID> {
    var columns = 1
    var visible = 0..<0
    var selection: ID?
    /// Where the selection was last.
    var index = 0
}

/// How wide the tiles of a grid are, and how far apart.
nonisolated struct GridLayout {
    static let margin = 20.0
    let minimum: Double
    let maximum: Double
    let spacing: Double
    let lineSpacing: Double

    var items: [GridItem] { [GridItem(.adaptive(minimum: minimum, maximum: maximum), spacing: spacing)] }

    /// As many as SwiftUI makes of `items`.
    func columns(in width: Double) -> Int {
        max(1, Int((width - 2 * Self.margin + spacing) / (minimum + spacing)))
    }
}

/// Where a key leads in a grid that is filled row by row. Pure logic.
nonisolated enum GridStep: CaseIterable {
    case left, right, up, down, first, last

    init?(_ key: KeyEquivalent) {
        switch key {
        case .leftArrow: self = .left
        case .rightArrow: self = .right
        case .upArrow: self = .up
        case .downArrow: self = .down
        case .home: self = .first
        case .end: self = .last
        default: return nil
        }
    }

    /// - Returns: Nil if there is nothing to select.
    func next(from current: Int?, count: Int, columns: Int, firstVisible: Int = 0) -> Int? {
        guard count > 0 else { return nil }
        switch self {
        case .first: return 0
        case .last: return count - 1
        default: break
        }
        guard let current else { return min(firstVisible, count - 1) }
        switch self {
        case .left: return max(current - 1, 0)
        case .right: return min(current + 1, count - 1)
        case .up: return current >= columns ? current - columns : current
        case .down:
            if current + columns < count { return current + columns }
            // Below the last full row there may be a shorter one.
            return current / columns < (count - 1) / columns ? count - 1 : current
        case .first, .last: return current
        }
    }
}

extension FocusedValues {
    /// The wallpaper that menu commands act on.
    @Entry var wallpaper: Wallpaper?
}
