import Foundation

extension Service.Kind {
    var title: String {
        switch self {
        case .nasa: "NASA"
        case .pixabay: "Pixabay"
        case .s3: String(localized: "S3 Storage")
        case .catalog: String(localized: "Web API")
        }
    }

    var symbol: String {
        switch self {
        case .nasa: "moon.stars.fill"
        case .pixabay: "camera.fill"
        case .s3: "externaldrive.fill"
        case .catalog: "curlybraces"
        }
    }

    /// What there is, and what the user needs for it.
    var summary: String {
        switch self {
        case .nasa: String(localized: "Films of Earth and space from NASA’s library. Free, and without an account.")
        case .pixabay: String(localized: "Thousands of free stock videos. You need your own free key from pixabay.com.")
        case .s3: String(localized: "Your own videos at Amazon S3, Cloudflare R2, Backblaze B2, MinIO and others.")
        case .catalog: String(localized: "Any API or JSON file that lists videos, with or without a key.")
        }
    }

    /// Where the videos are from. Pixabay wants people to see it next to the results.
    var website: URL? {
        switch self {
        case .nasa: URL(string: "https://images.nasa.gov")
        case .pixabay: URL(string: "https://pixabay.com/videos/")
        case .s3, .catalog: nil
        }
    }
}

extension Service {
    /// Tells apart two connectors of the same kind.
    var place: String? {
        switch self {
        case .nasa, .pixabay: nil
        case .s3(let settings): settings.folder.isEmpty ? settings.bucket : "\(settings.bucket)/\(settings.folder)"
        case .catalog(let settings): CatalogConnector.url(settings.address)?.host()
        }
    }
}

extension RemoteWallpaper {
    /// What is known about it, for example "NASA · 4K · 0:24".
    var summary: String {
        var parts = [creator]
        if width > 0 { parts.append(max(width, height) >= 3840 ? "4K" : "\(min(width, height))p") }
        if duration > 0 { parts.append(timeText(duration)) }
        if let size { parts.append(sizeText(size)) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
