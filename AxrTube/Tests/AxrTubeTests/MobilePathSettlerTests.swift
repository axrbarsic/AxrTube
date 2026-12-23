import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

struct MobilePathSettlerTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test func shortNetworkFlapNeverRebuildsStream() {
        var path = MobilePathSettler()
        let step1 = path.observe(isMobile: false, isForeground: true, now: start)
        #expect(!step1)
        for second in stride(from: 1.0, to: 60, by: 1) {
            let mobile = Int(second) % 8 < 4
            let step2 = path.observe(isMobile: mobile, isForeground: true, now: start.addingTimeInterval(second))
            #expect(!step2)
        }
        #expect(path.settled == false)
    }

    @Test func lastingChangeIsAppliedOnce() {
        var path = MobilePathSettler()
        _ = path.observe(isMobile: false, isForeground: false, now: start)
        let step3 = path.observe(isMobile: true, isForeground: false, now: start.addingTimeInterval(1))
        #expect(!step3)
        let step4 = path.observe(isMobile: true, isForeground: false, now: start.addingTimeInterval(17))
        #expect(step4)
        let step5 = path.observe(isMobile: true, isForeground: false, now: start.addingTimeInterval(18))
        #expect(!step5)
    }

    @Test func pictureReturnsOnlyOnScreen() {
        var path = MobilePathSettler()
        _ = path.observe(isMobile: true, isForeground: true, now: start)
        _ = path.observe(isMobile: false, isForeground: false, now: start.addingTimeInterval(1))
        let step6 = path.observe(isMobile: false, isForeground: false, now: start.addingTimeInterval(600))
        #expect(!step6)
        let step7 = path.observe(isMobile: false, isForeground: true, now: start.addingTimeInterval(601))
        #expect(step7)
    }
}
