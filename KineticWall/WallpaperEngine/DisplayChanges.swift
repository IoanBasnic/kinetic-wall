import CoreGraphics

/// What must change so that every connected display has exactly one wallpaper window.
nonisolated struct DisplayChanges: Equatable, Sendable {
    /// Displays without a window.
    let added: [Display]
    /// Displays whose window is in the wrong place or has the wrong size.
    let reframed: [Display]
    /// Displays that are gone but still have a window.
    let removed: Set<DisplayID>

    /// - Parameters:
    ///   - windows: Where the existing windows are now.
    ///   - connected: The displays that should have one.
    init(windows: [DisplayID: CGRect], connected: [Display]) {
        added = connected.filter { windows[$0.id] == nil }
        reframed = connected.filter { display in
            windows[display.id].map { $0 != display.frame } ?? false
        }
        removed = Set(windows.keys).subtracting(connected.map(\.id))
    }

    var isEmpty: Bool { added.isEmpty && reframed.isEmpty && removed.isEmpty }
}
