import Testing
@testable import KineticWall

struct ScenePointerTests {
    private let left = SIMD2(0.2, 0.5), right = SIMD2(1.2, 0.6)

    /// Follows a pointer for some time, and returns the result.
    private func following(_ pointer: ScenePointer = ScenePointer(), to place: SIMD2<Double>?, for seconds: Double, rate: Double = 60) -> ScenePointer {
        var pointer = pointer
        for _ in 0..<Int((seconds * rate).rounded()) { pointer.update(place, after: 1 / rate) }
        return pointer
    }

    private func distance(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { ((a - b) * (a - b)).sum().squareRoot() }

    @Test func itAppearsWhereThePointerIsAndIsNoticedGradually() {
        let first = following(to: left, for: 1.0 / 60)
        #expect(first.position == left, "It doesn't glide in from a corner")
        #expect(first.presence > 0 && first.presence < 0.1)
        #expect(following(to: left, for: 2).presence > 0.99)
    }

    @Test func itFollowsSmoothly() {
        let resting = following(to: left, for: 2), moving = following(resting, to: right, for: 0.1)
        #expect(distance(moving.position, left) > 0.2 && distance(moving.position, right) > 0.2, "On its way")
        #expect(moving.velocity.x > 1 && abs(moving.velocity.y) < moving.velocity.x)
        let arrived = following(moving, to: right, for: 2)
        #expect(distance(arrived.position, right) < 0.001 && distance(arrived.velocity, SIMD2()) < 0.01)
    }

    /// On battery there are fewer frames. The scene must not feel different because of that.
    @Test(arguments: [15.0, 20, 30, 120])
    func theNumberOfFramesMakesNoDifference(rate: Double) {
        let expected = following(following(to: left, for: 1), to: right, for: 0.2)
        let result = following(following(to: left, for: 1, rate: rate), to: right, for: 0.2, rate: rate)
        #expect(distance(result.position, expected.position) < 0.02)
        #expect(abs(result.presence - expected.presence) < 0.01)
    }

    @Test func onAnotherDisplayItIsForgottenSlowly() {
        let here = following(to: left, for: 2), leaving = following(here, to: nil, for: 0.5), gone = following(leaving, to: nil, for: 5)
        #expect(leaving.presence > 0.3 && leaving.presence < 0.9)
        #expect(leaving.position == here.position, "The scene goes back to itself where the pointer was")
        #expect(gone.presence < 0.01)
        let back = following(gone, to: right, for: 1.0 / 60)
        #expect(back.position == right && back.velocity.x < 0.01, "It comes back in its new place, without a push")
    }

    @Test func aPointerThatLiesAroundIsForgottenUntilItMoves() {
        let resting = following(to: left, for: ScenePointer.patience - 0.5)
        #expect(resting.presence > 0.99)
        let forgotten = following(resting, to: left, for: 6)
        #expect(forgotten.presence < 0.02)
        #expect(following(forgotten, to: left + SIMD2(0.01, 0), for: 1).presence > 0.9)
    }

    @Test func aFrameWithoutTimeChangesNothing() {
        let pointer = following(to: left, for: 1)
        #expect(following(pointer, to: right, for: 0) == pointer)
        var same = pointer
        same.update(right, after: 0)
        #expect(same == pointer)
    }
}
