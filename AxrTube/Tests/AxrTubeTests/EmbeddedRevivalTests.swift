import AVFoundation
import Testing
@testable import AxrTube
@testable import AxrStreaming

/// 28.12.2026: сообщение в наушниках, пауза больше минуты, нажатие «Пуск» — и тишина. За паузу iOS отобрала порт
/// у сервера кэша, плеер подключился заново, а пуск отклонил: новый элемент ещё не был готов.
@Suite("Пуск после долгой паузы", .serialized) @MainActor
struct EmbeddedRevivalTests {
    @Test func playAfterLostServerContinuesFromTheSamePlace() async throws {
        let player = EmbeddedPlayer()
        player.player.isMuted = true
        defer { player.stop() }
        let file = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let sound = try Data(contentsOf: file)
        let server = LoopbackHTTPServer { _ in .init(status: 200, contentType: "audio/mp4", body: sound) }
        let port = try #require(await server.start())
        let old = try #require(URL(string: "http://127.0.0.1:\(port)/old.m4a"))
        let item = AVPlayerItem(url: old)
        player.source = EmbeddedSource(id: "a", url: old, agent: "", isHLS: false, keeps: false)
        item.forwardPlaybackEndTime = CMTime(seconds: 20, preferredTimescale: 600)
        player.engine.beginSession()
        player.engine.install(item)
        try await wait("готов") { item.status == .readyToPlay }
        await item.seek(to: CMTime(seconds: 3, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)

        await server.loseListener()
        let spare = LoopbackHTTPServer { _ in .init(status: 200, contentType: "audio/mp4", body: sound) }
        player.route.revive = { current in
            guard current.lastPathComponent == "old.m4a", let port = await spare.ensureAlive() else { return nil }
            return URL(string: "http://127.0.0.1:\(port)/new.m4a")
        }
        player.play("remote")
        try await wait("подключён заново") { (player.player.currentItem?.asset as? AVURLAsset)?.url.lastPathComponent == "new.m4a" }
        try await wait("играет дальше") { player.time > 3.2 }
        #expect(player.time < 6 && player.player.rate > 0)
        #expect(player.player.currentItem?.forwardPlaybackEndTime.seconds == 20)
    }

    @Test func unopenedVideoStillWaitsForItsPlace() {
        let player = EmbeddedPlayer()
        defer { player.stop() }
        player.opening = 5
        player.engine.install(AVPlayerItem(url: URL(string: "http://127.0.0.1:9/none")!))
        #expect(!player.startForRoute(reason: "test", sessionIsActive: true))
        player.opening = nil
    }

    private func wait(_ what: Testing.Comment, _ done: () -> Bool) async throws {
        for _ in 0..<500 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(done(), what)
    }
}
