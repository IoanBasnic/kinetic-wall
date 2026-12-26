import SwiftData
import SwiftUI

/// Lets the user choose wallpapers of the library: several for a playlist, or one for a screen.
struct WallpaperPicker: View {
    /// Nil if several can be chosen.
    private let title: String?
    /// The one that is there now.
    private let current: UUID?
    private let finish: ([Wallpaper]) -> Void
    @Environment(\.dismiss) private var dismiss
    @Query(sort: Library.order) private var wallpapers: [Wallpaper]
    @State private var filter = LibraryFilter()
    /// In the order in which they were clicked.
    @State private var chosen: [Wallpaper] = []
    private static let layout = GridLayout(minimum: 150, maximum: 220, spacing: 14, lineSpacing: 14)

    init(add: @escaping ([Wallpaper]) -> Void) { (title, current, finish) = (nil, nil, add) }

    /// The first click is the choice.
    init(title: String, current: Wallpaper?, choose: @escaping (Wallpaper) -> Void) {
        (self.title, self.current) = (title, current?.id)
        finish = { $0.first.map(choose) }
    }

    var body: some View {
        let found = filter.apply(to: wallpapers)
        VStack(spacing: 0) {
            if let title { Text(title).font(.title3.bold()).padding(.top, 20) }
            TextField("Search", text: $filter.text, prompt: Text("Title or creator"))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .accessibilityLabel("Search")
                .padding([.horizontal, .top], 20)
            FilterBar(filter: $filter, creators: [])
            Divider()
            SelectableGrid(wallpapers: found, layout: Self.layout, opensWithReturn: title != nil, open: toggle) { wallpaper, isSelected, toggle in
                PickerTile(
                    wallpaper: wallpaper, isChosen: chosen.contains(wallpaper) || wallpaper.id == current, isSelected: isSelected, toggle: toggle
                )
            }
            .overlay {
                if found.isEmpty {
                    ContentUnavailableView(
                        "No Wallpapers", systemImage: Page.library.symbol,
                        description: wallpapers.isEmpty ? Text("Add videos to your library, or choose a scene on the Discover page.") : nil
                    )
                }
            }
            Divider()
            HStack {
                if title == nil { Text("\(chosen.count) chosen").foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if title == nil {
                    Button("Add") {
                        finish(chosen)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.isEmpty)
                }
            }
            .padding(20)
        }
        .frame(minWidth: 620, idealWidth: 760, minHeight: 440, idealHeight: 560)
    }

    private func toggle(_ wallpaper: Wallpaper) {
        guard title == nil else {
            finish([wallpaper])
            return dismiss()
        }
        if chosen.contains(wallpaper) { chosen.removeAll { $0 == wallpaper } } else { chosen.append(wallpaper) }
    }
}

/// Light like `WallpaperTile`, and for the same reason.
private struct PickerTile: View {
    let wallpaper: Wallpaper
    let isChosen: Bool
    let isSelected: Bool
    let toggle: () -> Void
    @Environment(Library.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            WallpaperThumbnail(wallpaper: wallpaper, library: library)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if isChosen {
                        Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.white, .tint).padding(6)
                    }
                }
                .clipShape(.rect(cornerRadius: 8))
                .overlay {
                    if isChosen { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 3) }
                }
                .overlay {
                    if isSelected { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary, lineWidth: 2).padding(-4) }
                }
            Text(wallpaper.title).font(.callout).lineLimit(1)
        }
        .contentShape(.rect)
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, toggle)
    }
}
