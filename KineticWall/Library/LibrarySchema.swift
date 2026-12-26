import Foundation
import SwiftData

/// The database layout of the first version with a library.
///
/// To change a model, give the old versions a copy of it here, and add a new version and a stage below.
/// Existing libraries then keep working.
nonisolated enum LibrarySchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [Wallpaper.self] }

    /// How a wallpaper looked before it could come from a connector.
    @Model
    final class Wallpaper {
        @Attribute(.unique) var id: UUID
        var title: String
        var creator: String
        var isFavorite: Bool
        var added: Date
        var styleName: String?
        var moodName: String?
        var colorName: String?
        var red: Double
        var green: Double
        var blue: Double
        var fileName: String
        var fileSize: Int
        var width: Int
        var height: Int
        var duration: Double
        var frameRate: Double

        /// Only the macro needs it. Nobody makes old wallpapers.
        init(id: UUID, title: String, creator: String, added: Date, fileName: String) {
            self.id = id
            self.title = title
            self.creator = creator
            self.added = added
            self.fileName = fileName
            (isFavorite, fileSize, width, height) = (false, 0, 0, 0)
            (red, green, blue, duration, frameRate) = (0, 0, 0, 0, 0)
        }
    }
}

/// Adds playlists. Wallpapers stay as they were.
nonisolated enum LibrarySchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] { [LibrarySchemaV1.Wallpaper.self, Playlist.self] }
}

/// Wallpapers remember where they were downloaded.
nonisolated enum LibrarySchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] { [Wallpaper.self, Playlist.self] }
}

nonisolated enum LibraryMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [LibrarySchemaV1.self, LibrarySchemaV2.self, LibrarySchemaV3.self] }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: LibrarySchemaV1.self, toVersion: LibrarySchemaV2.self),
            .lightweight(fromVersion: LibrarySchemaV2.self, toVersion: LibrarySchemaV3.self),
        ]
    }
}
