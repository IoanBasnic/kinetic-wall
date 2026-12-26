import SwiftUI

enum MenuBarMenu {
    /// How the app looks in the menu bar.
    static let symbol = "play.display"
}

/// The part of the menu bar menu that controls the wallpaper.
struct PlaybackMenu: View {
    @Environment(WallpaperEngine.self) private var engine

    var body: some View {
        if let problem = engine.problem {
            Text(problem)
            Divider()
        }
        if let limit = engine.playbackLimit, engine.hasWallpaper, !engine.isPaused {
            Text(limit.explanation)
        }
        PauseButton()
        NextButton()
    }
}

/// The part of the menu bar menu that is always there.
struct AppMenu: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open \(AppInfo.name)") {
            openWindow(id: MainWindow.id)
            // The app is usually in the background when its menu is used.
            NSApp.activate()
        }
        Divider()
        Button("Quit \(AppInfo.name)") { NSApp.terminate(nil) }
    }
}

struct PauseButton: View {
    @Environment(WallpaperEngine.self) private var engine

    var body: some View {
        Button(
            engine.isPaused ? "Resume" : "Pause",
            systemImage: engine.isPaused ? "play.fill" : "pause.fill",
            action: engine.togglePause
        )
        .disabled(!engine.hasWallpaper)
    }
}

struct NextButton: View {
    @Environment(Desktop.self) private var desktop

    var body: some View {
        Button("Next Wallpaper", systemImage: "forward.end.fill", action: desktop.showNext)
            .disabled(!desktop.canShowNext)
    }
}
