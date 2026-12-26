import AppKit

/// Names a display in a way that survives restarts, reconnections and rearranging.
nonisolated struct DisplayID: RawRepresentable, Hashable, Codable, CodingKeyRepresentable, Sendable {
    let rawValue: String
}

/// A connected display, reduced to what the engine needs.
nonisolated struct Display: Identifiable, Equatable, Sendable {
    let id: DisplayID
    /// As in System Settings, for example "Built-in Retina Display".
    let name: String
    /// In AppKit's global coordinates: points, measured from the bottom left of the main display.
    let frame: CGRect
    /// The part that windows can fill, without the menu bar and the Dock.
    let usableFrame: CGRect

    /// The width divided by the height.
    var shape: Double { frame.width / frame.height }
}

extension Display {
    /// The displays that show a desktop right now. Mirrored displays count as one.
    static func connected() -> [Display] {
        identify(NSScreen.screens.map { screen in
            let number = screen.cgDirectDisplayID ?? kCGNullDirectDisplay
            return (number, uuid(of: number), screen.localizedName, screen.frame, screen.visibleFrame)
        })
    }

    /// Uses each display's UUID as its identifier.
    ///
    /// If a UUID is missing or two displays report the same one, the display number stands in.
    /// That number can change after a restart, but no display is left without a wallpaper.
    nonisolated static func identify(
        _ screens: [(number: CGDirectDisplayID, uuid: String?, name: String, frame: CGRect, usableFrame: CGRect)]
    ) -> [Display] {
        var used: Set<String> = []
        return screens.map { screen in
            var id = "display-\(screen.number)"
            if let uuid = screen.uuid, used.insert(uuid).inserted {
                id = uuid
            }
            return Display(
                id: DisplayID(rawValue: id), name: screen.name, frame: screen.frame, usableFrame: screen.usableFrame
            )
        }
    }

    private static func uuid(of display: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
