import Foundation
import IOKit.ps

/// Reports changes of the power supply: plugging in and out, and about once a minute a new charge level.
final class PowerSource {
    /// Whether the Mac draws from a battery or an uninterruptible power supply right now.
    static var isLimited: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else { return false }
        return source as String != kIOPSACPowerValue
    }

    private let onChange: () -> Void
    private var runLoopSource: CFRunLoopSource?

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        // C functions can't hold on to Swift objects, so this object travels as a plain pointer.
        // That is safe because the notification ends in `deinit`.
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        runLoopSource = IOPSNotificationCreateRunLoopSource({ pointer in
            guard let pointer else { return }
            let source = Unmanaged<PowerSource>.fromOpaque(pointer).takeUnretainedValue()
            MainActor.assumeIsolated { source.onChange() }
        }, pointer)?.takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
    }

    isolated deinit {
        if let runLoopSource { CFRunLoopSourceInvalidate(runLoopSource) }
    }
}
