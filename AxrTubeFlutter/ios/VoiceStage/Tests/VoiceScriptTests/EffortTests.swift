import Foundation
import Testing
@testable import VoiceScript

@Suite struct EffortTests {
    @Test func `заморозка работой не считается`() {
        #expect(Effort.real(wall: 195, own: 1.4) == 1.4)
        #expect(Effort.real(wall: 2, own: 3.5) == 2)
        #expect(Effort.real(wall: 1, own: -0.1) == 0)
    }

    @Test func `отдых кончается, как только не нужен`() {
        let from = ProcessInfo.processInfo.systemUptime
        Effort.rest(600) { ProcessInfo.processInfo.systemUptime - from < 0.2 }
        #expect(ProcessInfo.processInfo.systemUptime - from < 2)
    }
}
