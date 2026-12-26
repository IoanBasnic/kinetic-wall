import AppKit

/// Draws one wallpaper on one display.
///
/// The wallpaper engine creates and controls them for the desktop. The app's own window uses them only
/// inside `WallpaperPreview`.
protocol WallpaperRenderer: AnyObject {
    /// Transparent until the first frame can be drawn.
    var view: NSView { get }

    /// Loads the wallpaper and returns once its first frame can be drawn.
    ///
    /// - Throws: An error with a message for the user if the wallpaper can't be shown.
    func prepare() async throws

    /// Can be called before `prepare()`; playback then starts as soon as possible.
    /// Until the first call the wallpaper is paused.
    func setPlayback(_ playback: Playback)

    /// Stops playback and frees its resources. The renderer can't be used again.
    func tearDown()
}
