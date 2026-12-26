import Foundation

/// Follows the pointer the way a scene should notice it: gently, and not forever.
///
/// Pure logic. Positions are measured in heights of the display from the top left.
nonisolated struct ScenePointer: Equatable, Sendable {
    private(set) var position = SIMD2<Double>()
    /// In heights per second.
    private(set) var velocity = SIMD2<Double>()
    /// How much the scene notices the pointer, from 0 to 1.
    private(set) var presence = 0.0

    private var last: SIMD2<Double>?
    private var restingFor = 0.0

    /// After this many seconds without a movement, the scene goes back to itself. Most of the time the
    /// pointer just lies around while its user reads or types.
    static let patience = 10.0

    /// - Parameters:
    ///   - pointer: Where the pointer is now. Nil if it is on another display.
    ///   - time: The seconds since the last call.
    mutating func update(_ pointer: SIMD2<Double>?, after time: Double) {
        guard time > 0 else { return }
        if let pointer, let last, Self.length(pointer - last) < 0.0005 { restingFor += time } else { restingFor = 0 }
        last = pointer

        let before = position
        if let pointer {
            // When it comes back, it should not glide over from where it left.
            position = presence < 0.02 ? pointer : position + (pointer - position) * Self.share(of: time, within: 0.10)
        }
        let moved = presence < 0.02 ? SIMD2() : (position - before) / time
        velocity += (moved - velocity) * Self.share(of: time, within: 0.18)

        let isNoticed = pointer != nil && restingFor < Self.patience
        presence += ((isNoticed ? 1 : 0) - presence) * Self.share(of: time, within: isNoticed ? 0.35 : 0.9)
    }

    /// How far to go towards a goal in this time. The result doesn't depend on the number of frames.
    private static func share(of time: Double, within duration: Double) -> Double { 1 - exp(-time / duration) }

    private static func length(_ vector: SIMD2<Double>) -> Double { (vector * vector).sum().squareRoot() }
}
