import CoreGraphics

/// The color that stands out most in a picture.
nonisolated struct DominantColor: Equatable, Sendable {
    let family: ColorFamily
    /// The average of the pixels in that family, from 0 to 1.
    let red: Double
    let green: Double
    let blue: Double

    /// Black, gray and white win only if no color fills this part of the picture. Most night
    /// scenes are nearly black, but people remember them by their color.
    private static let colorfulShare = 0.12

    init(family: ColorFamily, red: Double, green: Double, blue: Double) {
        self.family = family
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(of image: CGImage) {
        // A few thousand pixels say as much about the color as millions.
        let width = 64, height = 36
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
            context?.interpolationQuality = .medium
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }

        var sums: [ColorFamily: (count: Double, red: Double, green: Double, blue: Double)] = [:]
        for start in stride(from: 0, to: pixels.count, by: 4) {
            let red = Double(pixels[start]) / 255, green = Double(pixels[start + 1]) / 255, blue = Double(pixels[start + 2]) / 255
            var sum = sums[ColorFamily(red: red, green: green, blue: blue)] ?? (0, 0, 0, 0)
            sum.count += 1
            sum.red += red
            sum.green += green
            sum.blue += blue
            sums[ColorFamily(red: red, green: green, blue: blue)] = sum
        }

        let total = Double(width * height)
        let mostCommon = sums.max { $0.value.count < $1.value.count }
        let mostColorful = sums.filter { !$0.key.isNeutral && $0.value.count / total >= Self.colorfulShare }
            .max { $0.value.count < $1.value.count }
        guard let winner = mostColorful ?? mostCommon else {
            self.init(family: .black, red: 0, green: 0, blue: 0)
            return
        }
        let (family, sum) = winner
        self.init(family: family, red: sum.red / sum.count, green: sum.green / sum.count, blue: sum.blue / sum.count)
    }
}

extension ColorFamily {
    nonisolated var isNeutral: Bool { [.black, .gray, .white].contains(self) }

    /// The name most people would give a color. All values go from 0 to 1.
    nonisolated init(red: Double, green: Double, blue: Double) {
        let brightness = max(red, green, blue), range = brightness - min(red, green, blue)
        let saturation = brightness > 0 ? range / brightness : 0
        guard brightness >= 0.12 else { self = .black; return }
        guard saturation >= 0.15 else { self = brightness > 0.85 ? .white : .gray; return }

        // The position on the color wheel in degrees: red is 0, green 120, blue 240.
        var hue: Double
        switch brightness {
        case red: hue = (green - blue) / range
        case green: hue = 2 + (blue - red) / range
        default: hue = 4 + (red - green) / range
        }
        hue = (hue * 60 + 360).truncatingRemainder(dividingBy: 360)

        switch hue {
        case ..<15, 345...: self = saturation < 0.5 && brightness > 0.7 ? .pink : .red
        case ..<45: self = brightness < 0.6 ? .brown : .orange
        case ..<70: self = brightness < 0.45 ? .brown : .yellow
        case ..<160: self = .green
        case ..<195: self = .teal
        case ..<255: self = .blue
        case ..<290: self = .purple
        default: self = .pink
        }
    }
}
