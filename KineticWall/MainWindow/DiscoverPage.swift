import SwiftData
import SwiftUI

/// What the app brings along: its scenes, all of them in motion.
struct DiscoverPage: View {
    @Query(filter: Wallpaper.scenes) private var added: [Wallpaper]
    @Environment(Navigation.self) private var navigation

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Scenes").font(.title2.bold())
                    Text("Your Mac draws them live, for the size of each display. All of them react to the pointer.")
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 280, maximum: 480), spacing: 22, alignment: .top)],
                    alignment: .leading, spacing: 28
                ) {
                    ForEach(WallpaperScene.allCases, id: \.self) { scene in
                        SceneTile(scene: scene, wallpaper: added.first { $0.fileName == scene.fileName })
                    }
                }
                Divider()
                HStack(spacing: 14) {
                    Image(systemName: Page.connectors.symbol).font(.title).foregroundStyle(.tint).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Looking for videos?").font(.headline)
                        Text("Connect NASA, a stock library, or your own storage, and pick what you like.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Show Connectors") { navigation.page = .connectors }
                }
            }
            .padding(20)
        }
        .navigationTitle(Page.discover.title)
    }
}

private struct SceneTile: View {
    let scene: WallpaperScene
    /// Nil if it isn't in the library.
    let wallpaper: Wallpaper?
    @Environment(Library.self) private var library
    @Environment(Desktop.self) private var desktop
    @Environment(LockScreen.self) private var lockScreen
    @Environment(Navigation.self) private var navigation
    @State private var isAdding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Color.black
                .overlay { WallpaperPreview(scene: scene) }
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12))
            Text(scene.title).font(.headline).padding(.top, 3)
            Text(scene.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                if let wallpaper {
                    SetWallpaperMenu { WallpaperUseItems(wallpaper: wallpaper) }
                    Button("Show in Library") { navigation.show(wallpaper) }
                } else {
                    SetWallpaperMenu { UseItems { use in add { desktop.use($0, for: use, lockScreen) } } }
                    Button("Add to Library") { add { _ in } }
                }
            }
            .padding(.top, 3)
            .disabled(isAdding)
        }
        // Each tile has the same buttons. VoiceOver says which scene they belong to.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(scene.title)
    }

    private func add(then: @escaping (Wallpaper) -> Void) {
        isAdding = true
        Task {
            if let wallpaper = await library.add(scene) { then(wallpaper) }
            isAdding = false
        }
    }
}
