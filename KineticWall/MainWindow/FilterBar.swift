import SwiftUI

/// A row of menus that narrow down the wallpapers.
struct FilterBar: View {
    @Binding var filter: LibraryFilter
    let creators: [String]

    var body: some View {
        // In a narrow window the row scrolls instead of pushing the grid out of view.
        ScrollView(.horizontal) {
            menus.padding(.horizontal, 20).padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    private var menus: some View {
        HStack(spacing: 8) {
            TraitMenu(name: "Style", any: "Any Style", options: WallpaperStyle.allCases, title: \.title, selection: $filter.style)
            TraitMenu(name: "Color", any: "Any Color", options: ColorFamily.allCases, title: \.title, selection: $filter.color)
            TraitMenu(name: "Mood", any: "Any Mood", options: Mood.allCases, title: \.title, selection: $filter.mood)
            TraitMenu(name: "Resolution", any: "Any Resolution", options: ResolutionClass.allCases, title: \.title, selection: $filter.resolution)
            if !creators.isEmpty {
                TraitMenu(name: "Creator", any: "Any Creator", options: creators, title: \.self, selection: $filter.creator)
            }
            if filter.hasTraits {
                Button("Clear", systemImage: "xmark.circle.fill") { filter = LibraryFilter(text: filter.text) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Show wallpapers with any style, color, mood, resolution and creator")
            }
        }
    }
}

/// A menu without a label of its own, because the selected entry says enough.
struct TraitMenu<Option: Hashable>: View {
    let name: LocalizedStringKey
    let any: LocalizedStringKey
    let options: [Option]
    let title: KeyPath<Option, String>
    @Binding var selection: Option?

    var body: some View {
        TraitPicker(name: name, none: any, options: options, title: title, selection: $selection)
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
    }
}

/// Chooses one of the options, or none.
struct TraitPicker<Option: Hashable>: View {
    let name: LocalizedStringKey
    let none: LocalizedStringKey
    let options: [Option]
    let title: KeyPath<Option, String>
    @Binding var selection: Option?

    var body: some View {
        // SwiftUI can keep the entries of a menu long after it is gone. With this constant they hold on to
        // nothing else. Otherwise they would keep `self`, and with it everything the selection belongs to.
        let title = title
        Picker(name, selection: $selection) {
            Text(none).tag(Option?.none)
            Divider()
            ForEach(options, id: \.self) { Text($0[keyPath: title]).tag(Option?.some($0)) }
        }
    }
}
