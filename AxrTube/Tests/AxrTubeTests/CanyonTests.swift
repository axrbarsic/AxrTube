import Foundation
import Testing
@testable import AxrTube

@Suite("Полёт по ущелью") struct CanyonTests {
    private func fly(_ seconds: Double, rate: Double = 120, calm: Bool = false, energy: Double = 0.5) -> [CanyonFlight] {
        var flight = CanyonFlight(calm: calm)
        return (0..<Int(seconds * rate)).map { _ in
            flight.advance(by: 1 / rate, energy: energy, flash: 0)
            return flight
        }
    }

    /// Крен в обе стороны, нос вниз и вверх, скорость меняется. Но камера не переворачивается и не задевает дно.
    @Test func flightIsVariedAndSafe() throws {
        let path = fly(120)
        func range(_ value: (CanyonFlight) -> Double) throws -> ClosedRange<Double> {
            let all = path.map(value)
            return try #require(all.min())...(try #require(all.max()))
        }
        let roll = try range(\.roll), pitch = try range(\.pitch), speed = try range(\.speed), height = try range(\.y)
        #expect(roll.lowerBound < -0.2 && roll.upperBound > 0.2 && roll.lowerBound > -0.55 && roll.upperBound < 0.55)
        #expect(pitch.lowerBound < -0.22 && pitch.upperBound > 0.08)
        #expect(speed.upperBound > speed.lowerBound * 1.4 && speed.lowerBound > 1)
        #expect(height.upperBound - height.lowerBound > 1)
        #expect(path.allSatisfy { $0.y - Canyon.floor($0.z) >= 0.6 && abs($0.x - Canyon.center($0.z)) < 1.2 })
    }

    @Test func sixtyFramesFlyTheSameWay() throws {
        let fast = try #require(fly(20).last), slow = try #require(fly(20, rate: 60).last)
        #expect(abs(fast.z - slow.z) < 0.6 && abs(fast.y - slow.y) < 0.25)
    }

    @Test func calmFlightBarelySways() throws {
        let path = fly(60, calm: true).dropFirst(240), pitch = path.map(\.pitch)
        #expect(path.allSatisfy { abs($0.roll) < 0.06 })
        #expect(try #require(pitch.max()) - (try #require(pitch.min())) < 0.15)
    }

    @Test func voiceAddsSpeed() throws {
        let quiet = try #require(fly(10, energy: 0).last).z, loud = try #require(fly(10, energy: 0.8).last).z
        #expect(quiet > 10 && loud > quiet * 1.6)
    }
}
