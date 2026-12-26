import SwiftData
import SwiftUI

/// A large preview of one wallpaper, and everything about it.
struct WallpaperDetails: View {
    @Bindable var wallpaper: Wallpaper
    @Environment(Library.self) private var library
    @Environment(Desktop.self) private var desktop
    @Environment(Navigation.self) private var navigation
    @State private var isFileMissing = false
    @FocusState private var focus: Part?

    private enum Part { case picture, title, creator }

    var body: some View {
        VStack(spacing: 0) {
            WallpaperThumbnail(wallpaper: wallpaper, library: library)
                .overlay { WallpaperPreview(file: library.file(of: wallpaper)) }
                .aspectRatio(desktopShape, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12))
                // Otherwise the title would have the keyboard focus from the start, and the next key would
                // overwrite it.
                .focusable(interactions: .edit)
                .focused($focus, equals: .picture)
                .focusEffectDisabled()
                .onKeyPress(.escape) {
                    navigation.goBack()
                    return .handled
                }
                .padding([.horizontal, .top], 20)
                .frame(minHeight: 160)
            Form {
                if isFileMissing {
                    LabeledContent {
                        Button("Show Library Folder") { NSWorkspace.shared.open(library.videosFolder) }
                    } label: {
                        Label("The file of this wallpaper is missing. It was moved or deleted.", systemImage: "exclamationmark.triangle")
                    }
                }
                Section {
                    TextField("Title", text: $wallpaper.title).focused($focus, equals: .title)
                    TextField("Creator", text: $wallpaper.creator, prompt: Text("Unknown")).focused($focus, equals: .creator)
                    TraitPicker(name: "Style", none: "None", options: WallpaperStyle.allCases, title: \.title, selection: $wallpaper.style)
                    TraitPicker(name: "Mood", none: "None", options: Mood.allCases, title: \.title, selection: $wallpaper.mood)
                    TraitPicker(name: "Color", none: "None", options: ColorFamily.allCases, title: \.title, selection: $wallpaper.color)
                }
                Section {
                    if wallpaper.isScene {
                        LabeledContent("Kind", value: wallpaper.summary)
                    } else {
                        LabeledContent("Resolution", value: "\(wallpaper.width) × \(wallpaper.height)")
                        LabeledContent("Duration", value: wallpaper.durationText)
                        LabeledContent("Frame rate") {
                            Text("\(wallpaper.frameRate, format: .number.precision(.fractionLength(0...2))) per second")
                        }
                        LabeledContent("Size") { Text(Int64(wallpaper.fileSize), format: .byteCount(style: .file)) }
                    }
                    LabeledContent("Added") { Text(wallpaper.added, format: .dateTime.day().month().year()) }
                    if let origin = wallpaper.origin {
                        LabeledContent("Downloaded from") {
                            if let page = origin.page { Link(origin.name, destination: page) } else { Text(origin.name) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 180)
        }
        .navigationTitle(wallpaper.title)
        // While the user types, ⌘⌫ belongs to the text and not to the wallpaper.
        .focusedSceneValue(\.wallpaper, focus == .title || focus == .creator ? nil : wallpaper)
        .toolbar {
            FavoriteButton(wallpaper: wallpaper)
            if !wallpaper.isScene {
                Button("Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([library.file(of: wallpaper)])
                }
            }
            Button("Delete…", systemImage: "trash") { navigation.itemToDelete = .wallpaper(wallpaper) }
            SetWallpaperMenu { WallpaperUseItems(wallpaper: wallpaper) }
        }
        .onChange(of: [wallpaper.style?.rawValue, wallpaper.mood?.rawValue, wallpaper.color?.rawValue]) { library.save() }
        .defaultFocus($focus, .picture)
        .onAppear { isFileMissing = !FileManager.default.fileExists(atPath: library.file(of: wallpaper).path(percentEncoded: false)) }
        .onSubmit(finishEditing)
        .onDisappear(perform: finishEditing)
    }

    /// The preview is cropped like the wallpaper on the first display.
    private var desktopShape: Double { desktop.engine.displays.first?.shape ?? 16 / 9 }

    private func finishEditing() {
        guard !wallpaper.isDeleted, wallpaper.modelContext != nil else { return }
        if wallpaper.title.allSatisfy(\.isWhitespace) {
            wallpaper.title = ImportedWallpaper.title(for: library.file(of: wallpaper))
        }
        library.save()
    }
}
