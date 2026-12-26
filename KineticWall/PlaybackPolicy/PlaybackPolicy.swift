import Foundation

/// How a wallpaper plays, from least to most work for the Mac.
nonisolated enum Playback: Int, Comparable, Sendable {
    /// A still picture.
    case paused
    /// Fewer frames per second.
    case reduced
    case full

    static func < (a: Playback, b: Playback) -> Bool { a.rawValue < b.rawValue }
}

/// What the user wants while the Mac runs on its battery.
nonisolated enum BatteryBehavior: String, CaseIterable, Sendable {
    case keepPlaying
    case reduceQuality
    case pause
}

/// What the Mac is doing, as far as playback is concerned. The defaults describe normal use on mains power.
nonisolated struct SystemState: Equatable, Sendable {
    var isAsleep = false
    var isDisplayAsleep = false
    var isLocked = false
    /// Another user has taken over the screen with fast user switching.
    var isOtherUserActive = false

    /// Running on a battery or an uninterruptible power supply.
    var isOnBattery = false
    var isLowPowerModeOn = false
    var heat = ProcessInfo.ThermalState.nominal

    /// “Reduce motion” is on for the whole Mac.
    var reducesMotion = false

    /// Whether this user's desktop is on screen at all.
    var showsDesktop: Bool {
        !(isAsleep || isDisplayAsleep || isLocked || isOtherUserActive)
    }
}

/// Playback being held back, and why.
nonisolated struct PlaybackLimit: Equatable, Sendable {
    enum Reason: Sendable {
        case reducedMotion
        case battery
        case lowPowerMode
        case heat
    }

    let playback: Playback
    let reason: Reason
}

/// Decides how a wallpaper plays. Pure logic: the same input always gives the same answer.
nonisolated enum PlaybackPolicy {
    /// - Parameters:
    ///   - isPausedByUser: The user chose Pause.
    ///   - isCovered: Windows hide the wallpaper on this display.
    static func playback(
        isPausedByUser: Bool, isCovered: Bool, system: SystemState, onBattery behavior: BatteryBehavior
    ) -> Playback {
        if isPausedByUser || isCovered || !system.showsDesktop { return .paused }
        return limit(system: system, onBattery: behavior)?.playback ?? .full
    }

    /// How the wallpaper plays on the Lock Screen. It is the opposite of the desktop: only while the Mac is locked.
    static func lockScreenPlayback(
        isPausedByUser: Bool, system: SystemState, onBattery behavior: BatteryBehavior
    ) -> Playback {
        let isVisible = system.isLocked && !(system.isAsleep || system.isDisplayAsleep || system.isOtherUserActive)
        if isPausedByUser || !isVisible { return .paused }
        return limit(system: system, onBattery: behavior)?.playback ?? .full
    }

    /// Reduced playback shows at most this many frames per second.
    ///
    /// Drawing costs far more power than playing the file, and it depends mostly on the number of
    /// frames. A smaller picture would save little and look worse.
    static let reducedFrameRate = 15.0

    /// Reduced playback shows every second, third… frame, so that the remaining ones are evenly spaced.
    static func reducedStep(frameRate: Double) -> Int {
        // The margin keeps rounding from turning 30.0001 frames per second into every third frame.
        max(1, Int((frameRate / reducedFrameRate - 0.01).rounded(.up)))
    }

    /// The strictest limit that applies right now, or nil if the wallpaper may play normally.
    static func limit(system: SystemState, onBattery behavior: BatteryBehavior) -> PlaybackLimit? {
        // Among equally strict limits the first one is given as the reason.
        var limits: [PlaybackLimit] = []
        if system.reducesMotion { limits.append(PlaybackLimit(playback: .paused, reason: .reducedMotion)) }
        switch system.heat {
        case .critical: limits.append(PlaybackLimit(playback: .paused, reason: .heat))
        case .serious: limits.append(PlaybackLimit(playback: .reduced, reason: .heat))
        default: break
        }
        if system.isOnBattery {
            switch behavior {
            case .keepPlaying: break
            case .reduceQuality: limits.append(PlaybackLimit(playback: .reduced, reason: .battery))
            case .pause: limits.append(PlaybackLimit(playback: .paused, reason: .battery))
            }
        }
        if system.isLowPowerModeOn {
            limits.append(PlaybackLimit(playback: .reduced, reason: .lowPowerMode))
        }
        return limits.min { $0.playback < $1.playback }
    }
}
