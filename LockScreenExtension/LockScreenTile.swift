import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Our entry in System Settings > Wallpaper.
nonisolated enum LockScreenTile {
    /// - Parameters:
    ///   - provider: The identifier of the extension.
    ///   - picture: A file that System Settings may read.
    static func make(provider: String, picture: URL) -> NSObject? {
        let thumbnail = Blueprint.object(["image": .object(["url": .url(picture)])])
        let id = Blueprint.object([
            "id": .text("current"),
            "descriptor": .object([
                "provider": .text(provider), "identifier": .text("current"),
                "files": .list([]), "configuration": .data(Data("current".utf8)),
            ]),
        ])
        let choice = Blueprint.object([
            "id": id, "provider": .text(provider), "identifier": .text("current"), "name": .text("KineticWall"),
            "localizedDescription": .text(String(localized: "Your KineticWall wallpaper on the Lock Screen (experimental)")),
            "thumbnail": thumbnail, "isDownloaded": .flag(true), "options": .list([]),
        ])
        let item = Blueprint.object([
            "id": id, "localizedName": .text(String(localized: "Current Wallpaper")), "thumbnail": thumbnail, "choice": choice,
            "contentBadge": .choice("video"), "showInTopLevel": .flag(true), "sortOrder": .number(0), "disposability": .choice("none"),
        ])
        let group = Blueprint.object([
            "id": .object(["id": .text("kineticwall")]), "sortID": .object(["id": .text("kineticwall")]),
            "localizedName": .text("KineticWall"), "items": .list([item]), "sortOrder": .number(-50),
            "shouldHideItemLabels": .flag(false), "disposability": .choice("none"),
        ])
        let page = Blueprint.object([
            "groups": .list([group]), "refreshPolicy": .choice("default"), "isModificationDisabled": .flag(false),
        ])
        return PrivateObject.make(
            "WallpaperSettingsViewModelsXPC", entry: "WallpaperSettingsViewModels", .object(["desktop": page])
        )
    }

    /// Makes a small copy of a still picture in the extension's own folder, where System Settings may read it.
    ///
    /// The name follows the picture, because System Settings remembers what it has already loaded.
    static func smallPicture(of still: URL?, in folder: URL = .cachesDirectory) -> URL? {
        let name = still?.deletingPathExtension().lastPathComponent ?? "placeholder"
        let file = folder.appending(path: "tile-\(name).png")
        if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) { return file }
        guard let image = still.flatMap(small) ?? LockScreenPicture.placeholder()?.image else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        removeOldPictures(in: folder)
        guard let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, nil)
        return CGImageDestinationFinalize(target) ? file : nil
    }

    /// System Settings may still show the last ones, so they stay for a day.
    private static func removeOldPictures(in folder: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for file in files where file.lastPathComponent.hasPrefix("tile-") {
            guard let date = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  date < .now.addingTimeInterval(-24 * 60 * 60) else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func small(_ file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 640,
        ] as CFDictionary)
    }
}
