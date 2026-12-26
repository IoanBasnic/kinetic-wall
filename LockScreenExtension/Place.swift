import Foundation

/// Where macOS shows the wallpaper, and what it is doing there: a Space, a display, or the preview in
/// System Settings.
nonisolated struct Place: Equatable, Sendable {
    let id: String
    /// Nil if macOS didn't say.
    var size: CGSize?
    var scale = 2.0
    var display: UInt32?
    var isPreview = false
    var isLocked = false
    /// The display is dark, or the place is out of sight.
    var isSuspended = false

    /// Reads macOS's private objects. What is missing keeps its usual value.
    init(id: NSObject?, request: NSObject?) {
        self.id = (WallpaperInterface.value("id", in: id) as? UUID)?.uuidString ?? "unnamed"
        guard let request else { return }
        if let destination = WallpaperInterface.value("destination", in: request) {
            size = WallpaperInterface.value("size", in: destination) as? CGSize
            scale = WallpaperInterface.value("scaleFactor", in: destination) as? CGFloat ?? scale
            display = WallpaperInterface.value("directDisplayID", in: destination) as? UInt32
        }
        isPreview = WallpaperInterface.value("isPreview", in: request) as? Bool ?? false
        isLocked = Self.name(of: "presentationMode", in: request) == "locked"
        isSuspended = Self.name(of: "activityState", in: request)?.hasPrefix("suspended") ?? false
    }

    private static func name(of value: String, in request: NSObject) -> String? {
        WallpaperInterface.value(value, in: request).map { String(describing: $0) }
    }

    var description: String {
        [
            String(id.prefix(8)), size.map { "\(Int($0.width))×\(Int($0.height))" }, isPreview ? "preview" : nil,
            isLocked ? "locked" : "desktop", isSuspended ? "suspended" : nil,
        ].compactMap(\.self).joined(separator: " ")
    }
}
