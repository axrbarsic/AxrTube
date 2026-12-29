import Foundation
import Testing
@testable import Courier

/// Не проверка сети, а проверка, что сам движок ей не помеха.
@Suite(.serialized) struct SpeedTests {
    @Test func большойФайлИМелочь() async throws {
        let rig = try Rig(), clock = ContinuousClock()
        let big = try rig.write("большой.bin", Rig.noise(400_000_000))
        let one = await clock.measure { #expect(await rig.pass([big]).sent == nil) }
        let other = try Rig()
        for n in 0..<5000 { try other.write("Мелочь/\(n % 50)/\(n).txt", Rig.noise(3000)) }
        let many = await clock.measure { #expect(await other.pass([other.from.appending(path: "Мелочь")]).sent == nil) }
        print("СКОРОСТЬ: 400 МБ за \(one), 5000 мелких файлов за \(many)")
        #expect(many < .seconds(30))
    }
}
