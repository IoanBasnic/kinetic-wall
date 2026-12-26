import Foundation

/// Makes the right renderer for each wallpaper of the library.
final class WallpaperRenderers {
    private let videos = VideoRenderers()

    func renderer(for file: URL) -> any WallpaperRenderer {
        let name = file.lastPathComponent
        guard WallpaperScene.isScene(fileName: name) else { return videos.renderer(for: file) }
        return SceneRenderer(scene: Result { try WallpaperScene(fileName: name) })
    }
}
