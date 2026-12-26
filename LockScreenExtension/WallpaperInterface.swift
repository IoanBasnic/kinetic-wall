import AVFoundation
import Foundation

/// The private interface through which macOS talks to a wallpaper extension.
///
/// macOS describes it itself, so nothing is copied by hand. That also shows at once when an update of macOS
/// has changed it. The app then turns the feature off instead of guessing.
nonisolated enum WallpaperInterface {
    /// Other versions may work, but nobody has tried.
    static let knownVersions = 26...27

    private static let framework = "/System/Library/PrivateFrameworks/WallpaperExtensionKit.framework/WallpaperExtensionKit"

    /// The questions that macOS asks an extension. Nil if this macOS doesn't have the interface.
    static func questions() -> Protocol? {
        guard dlopen(framework, RTLD_LAZY) != nil else { return nil }
        return objc_getProtocol("WallpaperExtensionKit.WallpaperExtensionXPCProtocol")
    }

    /// Everything on this Mac that differs from what the extension was made for. Empty if it fits.
    ///
    /// The app and the extension both ask. Nothing is shown or changed by it.
    static func differences(
        version: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion, handler: AnyClass = WallpaperHandler.self
    ) -> [String] {
        guard knownVersions.contains(version) else { return ["macOS \(version)"] }
        guard let questions = questions() else { return ["no wallpaper interface"] }
        var differences = unanswered(by: handler, in: questions).map { "question \($0)" }
        if LockScreenTile.make(provider: "test", picture: URL(filePath: "/tile.png")) == nil { differences.append("settings tile") }
        if value("rawValue", in: SurfaceContext.reply(number: 4711)) as? UInt32 != 4711 { differences.append("surface number") }
        if !SurfaceContext.isAvailable { differences.append("drawing surface") }
        if !LockScreenPicture.fitsSnapshots { differences.append("still picture") }
        return differences
    }

    /// The questions that `type` has no answer for, or an answer with a different shape.
    static func unanswered(by type: AnyClass, in questions: Protocol) -> [String] {
        var count: UInt32 = 0
        guard let list = protocol_copyMethodDescriptionList(questions, true, true, &count) else { return ["all"] }
        defer { free(list) }
        return UnsafeBufferPointer(start: list, count: Int(count)).compactMap { question in
            guard let name = question.name else { return nil }
            if let answer = class_getInstanceMethod(type, name), let given = method_getTypeEncoding(answer),
               let expected = question.types, strcmp(given, expected) == 0 { return nil }
            return NSStringFromSelector(name)
        }
    }

    /// Reads a value inside one of macOS's private objects by its name.
    static func value(_ name: String, in object: Any?, depth: Int = 0) -> Any? {
        guard let object, depth < 6 else { return nil }
        for child in Mirror(reflecting: object).children {
            if child.label == name { return child.value }
            if let found = value(name, in: child.value, depth: depth + 1) { return found }
        }
        return nil
    }
}

/// A place in macOS's window system where a program can draw, and that another program can show.
nonisolated enum SurfaceContext {
    private static let creator = NSSelectorFromString("remoteContextWithOptions:")
    private static var type: NSObject.Type? { NSClassFromString("CAContext") as? NSObject.Type }

    static var isAvailable: Bool {
        guard let type, type.responds(to: creator) else { return false }
        return ["contextId", "layer", "setLayer:", "invalidate"].allSatisfy {
            type.instancesRespond(to: NSSelectorFromString($0))
        }
    }

    static func make(for display: UInt32?) -> (context: NSObject, number: UInt32)? {
        guard isAvailable else { return nil }
        let options = display.map { ["displayId": NSNumber(value: $0)] } ?? [:]
        guard let context = type?.perform(creator, with: options)?.takeUnretainedValue() as? NSObject,
              let number = (context.value(forKey: "contextId") as? NSNumber)?.uint32Value, number != 0 else { return nil }
        return (context, number)
    }

    static func close(_ context: NSObject) { context.perform(NSSelectorFromString("invalidate")) }

    /// The number in the form in which macOS expects it.
    static func reply(number: UInt32) -> NSObject? {
        PrivateObject.make("WallpaperRemoteContextXPC", entry: "UInt32", .number(Int(number)))
    }
}
