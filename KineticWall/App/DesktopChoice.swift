import Foundation

/// What the user can put on a display.
nonisolated enum DesktopChoice: Hashable, Sendable {
    case wallpaper(UUID)
    case playlist(UUID)

    var id: UUID {
        switch self {
        case .wallpaper(let id), .playlist(let id): id
        }
    }
}

/// Stored as one text, and a wallpaper as nothing but its identifier. The first version with a library
/// knew only wallpapers, so its settings can still be read.
nonisolated extension DesktopChoice: Codable {
    private static let playlistPrefix = "playlist:"

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer(), text = try container.decode(String.self)
        let isPlaylist = text.hasPrefix(Self.playlistPrefix)
        guard let id = UUID(uuidString: isPlaylist ? String(text.dropFirst(Self.playlistPrefix.count)) : text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown choice: \(text)")
        }
        self = isPlaylist ? .playlist(id) : .wallpaper(id)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .wallpaper(let id): try container.encode(id.uuidString)
        case .playlist(let id): try container.encode(Self.playlistPrefix + id.uuidString)
        }
    }
}

extension Wallpaper {
    var choice: DesktopChoice { .wallpaper(id) }
}

extension Playlist {
    var choice: DesktopChoice { .playlist(id) }
}
