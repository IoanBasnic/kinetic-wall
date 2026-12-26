import Foundation
import Testing
@testable import KineticWall

@MainActor
struct PowerSourceTests {
    /// macOS reports a new charge level or a new power supply with a message to a port of the app. The real
    /// ones can't be requested, so this test sends one to itself.
    @Test func aMessageFromMacOSArrives() async throws {
        var changes = 0
        let power = PowerSource { changes += 1 }
        let source = try #require(Mirror(reflecting: power).descendant("runLoopSource", "some"))
        let description = CFCopyDescription(source as CFTypeRef) as String
        let port = try #require(description.firstMatch(of: /port = ([0-9a-f]+)/).flatMap { mach_port_t($0.1, radix: 16) }, "\(description)")
        for expected in 1...3 {
            var message = mach_msg_header_t()
            message.msgh_bits = mach_msg_bits_t(MACH_MSG_TYPE_MAKE_SEND)
            message.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size)
            message.msgh_remote_port = port
            #expect(mach_msg(&message, MACH_SEND_MSG, message.msgh_size, 0, 0, 0, 0) == KERN_SUCCESS)
            try await eventually("The change arrives") { changes == expected }
        }
        withExtendedLifetime(power) {}
    }
}
