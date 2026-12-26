import AVFoundation

/// What the app writes into the videos it makes. The files then describe themselves, even without the library.
nonisolated enum WallpaperMetadata {
    /// The moment that stands for the wallpaper, in seconds.
    private static let thumbnailKey = "\(AppInfo.name.lowercased()).thumbnail-time"

    static func items(title: String, creator: String, thumbnailTime: Double?) -> [AVMetadataItem] {
        var items = [item(.quickTimeMetadataTitle, title as NSString, kCMMetadataBaseDataType_UTF8)]
        if !creator.isEmpty { items.append(item(.quickTimeMetadataArtist, creator as NSString, kCMMetadataBaseDataType_UTF8)) }
        if let thumbnailTime, let key = AVMetadataItem.identifier(forKey: thumbnailKey, keySpace: .quickTimeMetadata) {
            items.append(item(key, thumbnailTime as NSNumber, kCMMetadataBaseDataType_Float64))
        }
        return items
    }

    /// The moment chosen for the thumbnail, if the app has made this video and the user has chosen one.
    static func thumbnailTime(of video: AVAsset) async throws -> Double? {
        guard let key = AVMetadataItem.identifier(forKey: thumbnailKey, keySpace: .quickTimeMetadata) else { return nil }
        let metadata = try await video.load(.metadata)
        return try await AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: key).first?
            .load(.numberValue)?.doubleValue
    }

    private static func item(
        _ identifier: AVMetadataIdentifier, _ value: any NSCopying & NSObjectProtocol, _ type: CFString
    ) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value
        item.dataType = type as String
        return item
    }
}
