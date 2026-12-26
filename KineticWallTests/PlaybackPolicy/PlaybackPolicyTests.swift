import Foundation
import Testing
@testable import KineticWall

struct PlaybackPolicyTests {
    private typealias Heat = ProcessInfo.ThermalState

    /// What a visible wallpaper should do, written out by hand.
    ///
    /// One row per heat level and Low Power Mode setting. The columns are: on mains power, then
    /// on battery with the user's choice keep playing, reduce quality, pause.
    private static let expected: [(heat: Heat, lowPowerMode: Bool, mains: Playback, keep: Playback, reduce: Playback, pause: Playback)] = [
        (.nominal,  false, .full,    .full,    .reduced, .paused),
        (.fair,     false, .full,    .full,    .reduced, .paused),
        (.serious,  false, .reduced, .reduced, .reduced, .paused),
        (.critical, false, .paused,  .paused,  .paused,  .paused),
        (.nominal,  true,  .reduced, .reduced, .reduced, .paused),
        (.fair,     true,  .reduced, .reduced, .reduced, .paused),
        (.serious,  true,  .reduced, .reduced, .reduced, .paused),
        (.critical, true,  .paused,  .paused,  .paused,  .paused),
    ]

    @Test func everyCombination() throws {
        let either = [false, true]
        var checked = 0
        for row in Self.expected {
            for behavior in BatteryBehavior.allCases {
                for isOnBattery in either {
                    let whenVisible = switch (isOnBattery, behavior) {
                    case (false, _): row.mains
                    case (true, .keepPlaying): row.keep
                    case (true, .reduceQuality): row.reduce
                    case (true, .pause): row.pause
                    }
                    // The seven reasons why the wallpaper stands still, in every combination.
                    for hidden in 0..<128 {
                        func isSet(_ bit: Int) -> Bool { hidden >> bit & 1 == 1 }
                        let system = SystemState(
                            isAsleep: isSet(0), isDisplayAsleep: isSet(1), isLocked: isSet(2), isOtherUserActive: isSet(3),
                            isOnBattery: isOnBattery, isLowPowerModeOn: row.lowPowerMode, heat: row.heat, reducesMotion: isSet(6)
                        )
                        let playback = PlaybackPolicy.playback(
                            isPausedByUser: isSet(4), isCovered: isSet(5), system: system, onBattery: behavior
                        )
                        #expect(
                            playback == (hidden == 0 ? whenVisible : .paused),
                            "paused by user \(isSet(4)), covered \(isSet(5)), \(system), on battery: \(behavior)"
                        )
                        checked += 1
                    }
                }
            }
        }
        #expect(checked == 6144)
    }

    @Test func normalUseHasNoLimit() {
        for behavior in BatteryBehavior.allCases {
            #expect(PlaybackPolicy.limit(system: SystemState(), onBattery: behavior) == nil)
        }
    }

    @Test func theReasonIsTheStrictestLimit() {
        func reason(_ behavior: BatteryBehavior, lowPowerMode: Bool = false, heat: Heat = .nominal) -> PlaybackLimit.Reason? {
            let system = SystemState(isOnBattery: true, isLowPowerModeOn: lowPowerMode, heat: heat)
            return PlaybackPolicy.limit(system: system, onBattery: behavior)?.reason
        }
        #expect(reason(.keepPlaying) == nil)
        #expect(reason(.keepPlaying, lowPowerMode: true) == .lowPowerMode)
        #expect(reason(.reduceQuality, lowPowerMode: true) == .battery)
        #expect(reason(.pause, heat: .serious) == .battery, "Pausing is stricter than fewer frames")
        #expect(reason(.pause, heat: .critical) == .heat)
        #expect(reason(.reduceQuality, heat: .serious) == .heat)
        let still = SystemState(isOnBattery: true, heat: .critical, reducesMotion: true)
        #expect(PlaybackPolicy.limit(system: still, onBattery: .pause) == PlaybackLimit(playback: .paused, reason: .reducedMotion))
    }

    @Test func theLockScreenPlaysOnlyWhileItIsVisible() {
        for hidden in 0..<32 {
            func isSet(_ bit: Int) -> Bool { hidden >> bit & 1 == 1 }
            for isLocked in [false, true] {
                let system = SystemState(
                    isAsleep: isSet(0), isDisplayAsleep: isSet(1), isLocked: isLocked, isOtherUserActive: isSet(2), reducesMotion: isSet(4)
                )
                let playback = PlaybackPolicy.lockScreenPlayback(isPausedByUser: isSet(3), system: system, onBattery: .keepPlaying)
                #expect(playback == (isLocked && hidden == 0 ? .full : .paused))
                // Never both at once, so only one of them decodes.
                #expect(playback == .paused || PlaybackPolicy.playback(isPausedByUser: false, isCovered: false, system: system, onBattery: .keepPlaying) == .paused)
            }
        }
    }

    @Test func theLockScreenSavesPowerLikeTheDesktop() {
        for behavior in BatteryBehavior.allCases {
            for heat in [Heat.nominal, .fair, .serious, .critical] {
                for isOnBattery in [false, true] {
                    var system = SystemState(isOnBattery: isOnBattery, isLowPowerModeOn: false, heat: heat)
                    let desktop = PlaybackPolicy.playback(isPausedByUser: false, isCovered: false, system: system, onBattery: behavior)
                    system.isLocked = true
                    #expect(PlaybackPolicy.lockScreenPlayback(isPausedByUser: false, system: system, onBattery: behavior) == desktop)
                }
            }
        }
    }

    @Test(arguments: [(15.0, 1), (24, 2), (29.97, 2), (30, 2), (30.0001, 2), (50, 4), (60, 4), (120, 8), (1, 1)])
    func reducedPlaybackKeepsEveryNthFrame(frameRate: Double, step: Int) {
        #expect(PlaybackPolicy.reducedStep(frameRate: frameRate) == step)
    }
}
