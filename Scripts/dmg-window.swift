// Arranges the window that appears when someone opens the DMG: the app on the left, Applications on the right, and a
// picture that says what to do. Called by make-dmg.sh.
//
//   swift dmg-window.swift <mounted volume> <name of the app>
import AppKit

let volume = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
let app = CommandLine.arguments[2]
let window = CGSize(width: 640, height: 420), iconSize = 128
let places = ["\(app).app": CGPoint(x: 170, y: 190), "Applications": CGPoint(x: 470, y: 190)]

// MARK: - The picture behind the icons

/// - Parameter scale: 2 for displays with twice as many pixels.
func picture(scale: CGFloat) -> NSBitmapImageRep {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(window.width * scale), pixelsHigh: Int(window.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    image.size = window
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    // Light, because Finder writes the names of the icons in black here, also in dark mode.
    NSGradient(starting: NSColor(red: 0.97, green: 0.96, blue: 1, alpha: 1), ending: NSColor(red: 0.86, green: 0.88, blue: 0.99, alpha: 1))!
        .draw(in: CGRect(origin: .zero, size: window), angle: -90)

    let arrow = NSBezierPath(), middle = window.height - places["Applications"]!.y
    arrow.move(to: CGPoint(x: 272, y: middle))
    arrow.line(to: CGPoint(x: 362, y: middle))
    arrow.move(to: CGPoint(x: 340, y: middle + 20))
    arrow.line(to: CGPoint(x: 364, y: middle))
    arrow.line(to: CGPoint(x: 340, y: middle - 20))
    (arrow.lineWidth, arrow.lineCapStyle, arrow.lineJoinStyle) = (7, .round, .round)
    NSColor(red: 0.42, green: 0.36, blue: 0.86, alpha: 1).setStroke()
    arrow.stroke()

    func write(_ text: String, size: CGFloat, weight: NSFont.Weight, gray: CGFloat, fromTop: CGFloat, height: CGFloat) {
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor(white: gray, alpha: 1), .paragraphStyle: centered,
        ]).draw(in: CGRect(x: 30, y: window.height - fromTop - height, width: window.width - 60, height: height))
    }
    write("Drag \(app) into Applications", size: 22, weight: .semibold, gray: 0.15, fromTop: 40, height: 30)
    write("Then open it there.", size: 14, weight: .medium, gray: 0.25, fromTop: 318, height: 20)
    write(
        "If macOS stops you the first time: System Settings › Privacy & Security › Open Anyway",
        size: 12, weight: .regular, gray: 0.35, fromTop: 344, height: 18
    )
    return image
}

let folder = volume.appending(path: ".background", directoryHint: .isDirectory), file = folder.appending(path: "background.tiff")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let both = NSImage(size: window)
both.addRepresentation(picture(scale: 1))
both.addRepresentation(picture(scale: 2))
try both.tiffRepresentation(using: .lzw, factor: 0)!.write(to: file)

// MARK: - The file in which Finder keeps the arrangement (.DS_Store)

extension Data {
    mutating func add(_ number: Int) { Swift.withUnsafeBytes(of: UInt32(truncatingIfNeeded: number).bigEndian) { append(contentsOf: $0) } }
    mutating func add(_ text: String) { append(contentsOf: text.utf8) }
    mutating func fill(to size: Int) { append(Data(count: Swift.max(0, size - count))) }
}

struct Entry {
    let name: String
    let kind: String
    let value: Data

    static func blob(_ name: String, _ kind: String, _ data: Data) -> Entry {
        var value = Data("blob".utf8)
        value.add(data.count)
        return Entry(name: name, kind: kind, value: value + data)
    }

    var bytes: Data {
        var bytes = Data()
        bytes.add(name.utf16.count)
        for letter in name.utf16 { Swift.withUnsafeBytes(of: letter.bigEndian) { bytes.append(contentsOf: $0) } }
        bytes.add(kind)
        return bytes + value
    }
}

func list(_ values: [String: Any]) throws -> Data { try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0) }

var entries = [
    Entry.blob(".", "bwsp", try list([
        "WindowBounds": "{{240, 180}, {\(Int(window.width)), \(Int(window.height))}}", "ShowSidebar": false, "ShowToolbar": false, "ShowStatusBar": false,
        "ShowPathbar": false, "ShowTabView": false, "ContainerShowSidebar": false, "PreviewPaneVisibility": false, "SidebarWidth": 0,
    ])),
    Entry.blob(".", "icvp", try list([
        "viewOptionsVersion": 1, "arrangeBy": "none", "iconSize": Double(iconSize), "textSize": 13.0, "gridSpacing": 100.0, "gridOffsetX": 0.0, "gridOffsetY": 0.0,
        "labelOnBottom": true, "showItemInfo": false, "showIconPreview": true, "backgroundType": 2, "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0,
        "backgroundColorBlue": 1.0,
    ])),
    Entry.blob(".", "pBBk", try file.bookmarkData(options: .suitableForBookmarkFile)),
    Entry(name: ".", kind: "vSrn", value: Data("long".utf8) + Data([0, 0, 0, 1])),
    // Icons, whatever the user prefers elsewhere.
    Entry(name: ".", kind: "vstl", value: Data("typeicnv".utf8)),
]
for (name, place) in places {
    var data = Data()
    data.add(Int(place.x))
    data.add(Int(place.y))
    data.append(contentsOf: [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0, 0])
    entries.append(.blob(name, "Iloc", data))
}
// Finder expects them in this order.
entries.sort { ($0.name.lowercased(), $0.kind) < ($1.name.lowercased(), $1.kind) }

// The file is a small file system of its own, with blocks whose sizes are powers of two. All entries fit into one node.
var node = Data()
node.add(0)
node.add(entries.count)
for entry in entries { node.append(entry.bytes) }
var nodeSize = 4096
while nodeSize < node.count { nodeSize *= 2 }
node.fill(to: nodeSize)

let headSize = 2048, treeSize = 32, headPlace = 2048, treePlace = 64, nodePlace = max(4096, nodeSize)
func address(_ place: Int, _ size: Int) -> Int { place | size.trailingZeroBitCount }

var tree = Data()
// The node, the number of levels above it, the entries, the nodes and the size of a page.
for number in [2, 0, entries.count, 1, 4096] { tree.add(number) }
tree.fill(to: treeSize)

var head = Data()
head.add(3)
head.add(0)
for number in [address(headPlace, headSize), address(treePlace, treeSize), address(nodePlace, nodeSize)] { head.add(number) }
head.fill(to: 8 + 256 * 4)
head.add(1)
head.append(4)
head.add("DSDB")
head.add(1)
// What is free, for each size of a block.
let end = nodePlace + nodeSize
var free: [Int: [Int]] = [5: [32, 96], 7: [128], 8: [256], 9: [512], 10: [1024]]
if nodePlace > 4096 { free[12] = [4096] }
for size in stride(from: end.trailingZeroBitCount, to: 31, by: 1) where end.nonzeroBitCount == 1 { free[size, default: []].append(1 << size) }
for size in 0..<32 {
    head.add(free[size]?.count ?? 0)
    for place in free[size] ?? [] { head.add(place) }
}
head.fill(to: headSize)

var store = Data()
store.add(1)
store.add("Bud1")
for number in [headPlace, headSize, headPlace] { store.add(number) }
// All places in the file count from its fifth byte.
func put(_ block: Data, at place: Int) {
    store.fill(to: place + 4 + block.count)
    store.replaceSubrange(place + 4..<place + 4 + block.count, with: block)
}
put(tree, at: treePlace)
put(head, at: headPlace)
put(node, at: nodePlace)
try store.write(to: volume.appending(path: ".DS_Store"))
