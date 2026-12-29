import Foundation
import Testing
@testable import Courier

/// Два курьера на одном компьютере находят друг друга сами, как настоящие устройства.
@MainActor @Suite(.serialized) struct CourierTests {
    let rig = try! Rig()

    private func make(_ name: String) -> Courier { Courier(home: rig.root.appending(path: name), target: rig.target, name: name) }

    private func wait(_ seconds: Double = 20, _ isTrue: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 20) {
            if isTrue() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return isTrue()
    }

    @Test func находитСпрашиваетОдинРазИПродолжаетПослеПерезапуска() async throws {
        let word = UUID().uuidString, phone = make("iPhone"), mac = make("iMac"), stranger = make("Чужой")
        phone.start(word: word); mac.start(word: word); stranger.start(word: "другой аккаунт")
        #expect(await wait { phone.peers.map(\.name) == ["iMac"] && mac.peers.map(\.name) == ["iPhone"] })
        #expect(stranger.peers.isEmpty)

        let small = try rig.write("Папка/a.txt", Data("привет".utf8)).deletingLastPathComponent()
        try phone.send([small], to: phone.peers[0])
        #expect(await wait { mac.question?.peer.name == "iPhone" && phone.parcels[0].stage == .asking })
        // Человек может думать долго: связь за это время не рвётся.
        mac.answer(true)
        #expect(await wait { phone.parcels[0].stage == .done && mac.parcels[0].stage == .done })
        #expect(rig.read("Папка/a.txt") == Data("привет".utf8))

        let data = Rig.noise(600_000_000), big = try rig.write("фильм.bin", data)
        try phone.send([big], to: phone.peers[0])
        #expect(await wait { mac.parcels[0].done > 50_000_000 && mac.parcels[0].stage == .moving })
        // Приложение на компьютере пропало посреди передачи и открылось заново.
        mac.stop()
        #expect(await wait { phone.parcels[0].stage != .moving })
        #expect(phone.parcels[0].stage == .waiting && rig.read("фильм.bin") == nil)
        try await Task.sleep(for: .milliseconds(500))
        let again = make("iMac")
        #expect(again.parcels[0].done > 0)
        again.start(word: word)
        #expect(await wait(30) { phone.parcels[0].stage == .done && again.parcels[0].stage == .done })
        #expect(again.question == nil, "второй раз не спрашивает")
        #expect(rig.read("фильм.bin") == data)
        phone.stop(); again.stop(); stranger.stop()
    }

    @Test func отменаУбираетНедокачанное() async throws {
        let word = UUID().uuidString, phone = make("iPhone"), mac = make("iMac")
        phone.start(word: word); mac.start(word: word)
        #expect(await wait { !phone.peers.isEmpty })
        try phone.send([try rig.write("большой.bin", Rig.noise(600_000_000))], to: phone.peers[0])
        #expect(await wait { mac.question != nil })
        mac.answer(true)
        #expect(await wait { mac.parcels.first?.done ?? 0 > 0 })
        mac.forget(mac.parcels[0].id)
        #expect(await wait { phone.parcels[0].stage == .stuck })
        #expect(phone.parcels[0].problem == "На другом устройстве отменили")
        let inbox = rig.root.appending(path: "iMac/inbox").path
        #expect(await wait { ((try? FileManager.default.contentsOfDirectory(atPath: inbox)) ?? []).isEmpty })
        phone.stop(); mac.stop()
    }
}
