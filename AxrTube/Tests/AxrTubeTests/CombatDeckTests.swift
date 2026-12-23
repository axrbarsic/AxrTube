import Foundation
import os
import Testing
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrTubeCore

@Suite("Экран боевого режима") struct CombatDeckTests {
    @Test func kilobytesStayKilobytes() {
        #expect(TrafficFormatter.kilobytes(0) == "0 КБ")
        #expect(TrafficFormatter.kilobytes(48_200) == "48 КБ")
        #expect(TrafficFormatter.kilobytes(3_440_000) == "3\u{202F}440 КБ")
        #expect(TrafficFormatter.kilobytes(99_999_499) == "99\u{202F}999 КБ")
        #expect(TrafficFormatter.kilobytes(120_000_000) == "120 МБ")
    }

    @Test func supplyFollowsPlayhead() {
        let ranges = [0.0...100, 200.0...250]
        let here = CombatSupply(ranges: ranges, time: 40, duration: 600, isComplete: false)
        #expect(here.ahead == 60 && here.fraction == 0.25)
        // Перемотали туда, где ничего не скачано.
        #expect(CombatSupply(ranges: ranges, time: 150, duration: 600, isComplete: false).ahead == 0)
        #expect(CombatSupply(ranges: [], time: 10, duration: 0, isComplete: false).fraction == 0)
        let whole = CombatSupply(ranges: [], time: 40, duration: 600, isComplete: true)
        #expect(whole.ahead == 560 && whole.fraction == 1)
    }

    /// Байты видны, пока ответ ещё идёт, и в конце не считаются дважды.
    @Test func bytesAreCountedWhileLoading() {
        let meter = TrafficMeter(), start = Date(timeIntervalSinceReferenceDate: 1_000), task = NSObject()
        let received = OSAllocatedUnfairLock<Int?>(initialState: nil)
        meter.began(ObjectIdentifier(task), at: start) { received.withLock { $0 } }
        #expect(meter.snapshot(at: start.addingTimeInterval(0.1)).video == 0)
        received.withLock { $0 = 30_000 }
        let middle = meter.snapshot(at: start.addingTimeInterval(0.3))
        #expect(middle.video == 30_000 && abs(middle.speed(at: start.addingTimeInterval(0.3)) - 30_000) < 1)
        received.withLock { $0 = 50_000 }
        #expect(meter.snapshot(at: start.addingTimeInterval(0.4)).video == 50_000)
        meter.finished(ObjectIdentifier(task), bytes: 51_000, from: start, to: start.addingTimeInterval(0.5))
        #expect(meter.snapshot(at: start.addingTimeInterval(0.6)).launch == 51_000)
        let curve = meter.snapshot(at: start.addingTimeInterval(0.6)).curve(at: start.addingTimeInterval(0.6), seconds: 10, points: 11)
        #expect(curve.count == 11 && curve[0] == 0 && curve[10] > 50_000)
    }

    @Test func fingerOnScrubber() {
        // Касание рядом с ползунком переносит ровно туда, куда попал палец.
        var tap = ScrubGrip(finger: 120, knob: 100)
        #expect(tap.fraction(finger: 122, width: 400) == 0.305)
        // Если повести, ползунок едет от своего места.
        #expect(tap.fraction(finger: 160, width: 400) == 0.35)
        #expect(tap.fraction(finger: 121, width: 400) == 0.2525)
        var far = ScrubGrip(finger: 300, knob: 100)
        #expect(far.fraction(finger: 320, width: 400) == 0.8)
        #expect(far.fraction(finger: 900, width: 400) == 1 && far.fraction(finger: -5, width: 400) == 0)
        #expect(far.fraction(finger: 10, width: 0) == 0)
    }

    private func box(_ type: String, _ body: [UInt8]) -> [UInt8] { word(body.count + 8) + Array(type.utf8) + body }
    private func word(_ value: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(value >> $0 & 0xFF) } }

    @Test func packetsOfMP4Segment() throws {
        // Размеры лежат после длительностей: флаги 0x301.
        let sizes = [3, 5, 2]
        let trun = box("trun", word(0x301) + word(3) + word(0) + sizes.flatMap { word(1024) + word($0) })
        let moof = box("moof", box("mfhd", word(0) + word(1)) + box("traf", box("tfhd", word(0x20000) + word(1)) + trun))
        let mdat = box("mdat", [0x21, 1, 2, 0x21, 3, 4, 5, 6, 0x21, 7])
        let found = try #require(FragmentedAAC(Data(box("styp", word(0)) + moof + mdat), duration: 3 * 1024 / 44_100))
        #expect(found.packets.map(\.count) == sizes && found.sampleRate == 44_100 && found.channels == 2)
        #expect(FragmentedAAC(Data(moof + mdat.dropLast(4)), duration: 1) == nil)
        #expect(FragmentedAAC(Data([0xFF, 0xF1, 0, 0]), duration: 1) == nil)
    }

    @Test func commonSizeOfPackets() throws {
        let traf = box("traf", box("tfhd", word(0x20010) + word(1) + word(4)) + box("trun", word(0) + word(2)))
        let found = try #require(FragmentedAAC(Data(box("moof", traf) + box("mdat", [1, 2, 3, 4, 5, 6, 7, 8])), duration: 1))
        #expect(found.packets == [Data([1, 2, 3, 4]), Data([5, 6, 7, 8])] && found.channels == 1)
    }
}
