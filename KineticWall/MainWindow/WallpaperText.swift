import CoreMedia
import Foundation

extension Wallpaper {
    /// The most important facts, for example "4K · 0:24".
    var summary: String { isScene ? String(localized: "Interactive scene") : "\(resolutionText) · \(durationText)" }

    var durationText: String { timeText(duration) }

    /// The usual name for the size, for example "4K" or "1080p".
    var resolutionText: String {
        switch max(width, height) {
        case 7680...: "8K"
        case 3840...: "4K"
        default: "\(min(width, height))p"
        }
    }
}

/// For example "0:24" or "1:02:05". Not made by a formatter, which is too slow for scrolling.
nonisolated func timeText(_ seconds: Double) -> String {
    let total = Int(seconds.rounded()), hours = total / 3600, minutes = total / 60 % 60
    func twoDigits(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
    return hours > 0
        ? "\(hours):\(twoDigits(minutes)):\(twoDigits(total % 60))" : "\(minutes):\(twoDigits(total % 60))"
}

/// For example "850 KB", "46 MB" or "1.2 GB". Not made by a formatter either.
nonisolated func sizeText(_ bytes: Int64) -> String {
    switch bytes {
    case ..<1_000_000: "\(max(1, bytes / 1000)) KB"
    case ..<1_000_000_000: "\((bytes + 500_000) / 1_000_000) MB"
    default: "\(bytes / 1_000_000_000).\(bytes % 1_000_000_000 / 100_000_000) GB"
    }
}

/// With hundredths of a second, for example "0:24.07".
nonisolated func preciseTimeText(_ seconds: Double) -> String {
    let hundredths = Int((seconds * 100).rounded())
    return timeText(Double(hundredths / 100)) + (hundredths % 100 < 10 ? ".0" : ".") + "\(hundredths % 100)"
}

nonisolated extension WallpaperScene {
    var title: String {
        switch self {
        case .drift: String(localized: "Color Drift")
        case .fireflies: String(localized: "Fireflies")
        case .rain: String(localized: "Night Rain")
        }
    }

    /// What there is to see, and what the pointer does.
    var summary: String {
        switch self {
        case .drift: String(localized: "Colors that flow like silk. The pointer bends their folds.")
        case .fireflies: String(localized: "A meadow at dusk. The fireflies come to the pointer, and the grass makes way.")
        case .rain: String(localized: "A wet street at night. The pointer is your umbrella.")
        }
    }
}

extension VideoEditor {
    /// What will be saved, for example "3840 × 2160 pixels, 0:12, 30 frames per second".
    var resultText: String {
        let size = edit.outputSize(of: size), pixels = "\(Int(size.width)) × \(Int(size.height))"
        let timing = edit.timing(frameDuration: details.frameDuration, total: details.duration)
        let rate = timing.framesPerSecond.formatted(.number.precision(.fractionLength(0...2)))
        return String(localized: "\(pixels) pixels, \(timeText(timing.duration.seconds)), \(rate) frames per second")
    }
}

extension VideoEdit.SizeLimit {
    var title: String {
        switch self {
        case .ultraHD: "4K"
        case .quadHD: "1440p"
        case .fullHD: "1080p"
        }
    }
}

extension WallpaperStyle {
    var title: String {
        switch self {
        case .nature: String(localized: "Nature")
        case .city: String(localized: "City")
        case .space: String(localized: "Space")
        case .abstract: String(localized: "Abstract")
        case .animation: String(localized: "Animation")
        case .games: String(localized: "Games")
        case .people: String(localized: "People")
        case .other: String(localized: "Other")
        }
    }
}

extension Mood {
    var title: String {
        switch self {
        case .calm: String(localized: "Calm")
        case .cheerful: String(localized: "Cheerful")
        case .cozy: String(localized: "Cozy")
        case .dreamy: String(localized: "Dreamy")
        case .energetic: String(localized: "Energetic")
        case .focused: String(localized: "Focused")
        case .dark: String(localized: "Dark")
        }
    }
}

extension ColorFamily {
    var title: String {
        switch self {
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .teal: String(localized: "Teal")
        case .blue: String(localized: "Blue")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .brown: String(localized: "Brown")
        case .black: String(localized: "Black")
        case .gray: String(localized: "Gray")
        case .white: String(localized: "White")
        }
    }
}

extension ResolutionClass {
    var title: String {
        switch self {
        case .upTo1080p: String(localized: "1080p and Below")
        case .around1440p: String(localized: "1440p")
        case .atLeast4K: String(localized: "4K and Above")
        }
    }
}
