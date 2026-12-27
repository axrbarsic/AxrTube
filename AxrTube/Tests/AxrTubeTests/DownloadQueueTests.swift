import Foundation
import Testing
@testable import AxrModels
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Очередь загрузок", .serialized) @MainActor struct DownloadQueueTests {
    private actor Probe {
        private(set) var asked: [String] = [], inside = 0, most = 0
        /// Держит запрос, как медленная сеть, и считает, сколько их идёт вместе.
        func hold(_ id: String) async {
            asked.append(id)
            inside += 1
            most = max(most, inside)
            try? await Task.sleep(for: .milliseconds(300))
            inside -= 1
        }
    }

    /// Запускает очередь, пока не спросят `count` роликов или не пройдёт `limit`.
    private func run(news: Int, asked: [String] = [], isMobile: Bool = false, isWiFi: Bool? = nil, count: Int, limit: Duration = .seconds(5),
                     error: APIError = .unavailable("нет звука")) async -> Probe {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let origin = StreamTestOrigin(), probe = Probe()
        defer { origin.close(); try? FileManager.default.removeItem(at: root) }
        let cache = StreamSegmentCache(root: root.appendingPathComponent("c"), pinnedRoot: root.appendingPathComponent("p"))
        let library = PinnedStreamLibrary(fileURL: root.appendingPathComponent("pins.json"), cache: cache)
        let proxy = HLSCachingProxy(cache: cache, configuration: origin.configuration, estimateKey: "t.\(UUID())", policy: { .combat })
        let completer = PinnedStreamCompleter(cache: cache, proxy: proxy, configuration: origin.configuration, addressGap: 0,
                                              hasFreeWiFi: { isWiFi ?? !isMobile },
                                              network: { (true, isMobile) })
        for id in asked { await library.pin(Video(id: id, title: id, channelTitle: "К"), progress: 0, isComplete: false, light: true) }
        for index in 0..<news {
            await library.pin(Video(id: "n\(index)", title: "", channelTitle: "К"), progress: 0, isComplete: false, light: true, fromNews: true)
        }
        await completer.setLightResolver { id, _ in await probe.hold(id); throw error }
        await completer.start(pending: { @MainActor in library.pendingInOrder(onlyLight: true, hasFreeWiFi: isWiFi ?? !isMobile) },
                              report: { _, _, _ in })
        let deadline = ContinuousClock.now + limit
        while await probe.asked.count < count, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        await completer.suspendTransfers()
        return probe
    }

    @Test func newsGoThreeAtOnceNewestFirst() async {
        let probe = await run(news: 6, count: 3)
        #expect(await probe.most == 3)
        #expect(Set(await probe.asked.prefix(3)) == ["n5", "n4", "n3"])
    }

    @Test func askedVideoHasItsOwnPlace() async {
        let probe = await run(news: 6, asked: ["mine"], count: 4)
        #expect(await probe.asked.contains("mine"))
        #expect(await probe.most <= 4)
    }

    @Test func mobileNetworkGoesOneByOne() async {
        let probe = await run(news: 3, asked: ["a", "b", "c"], isMobile: true, count: 3)
        #expect(await probe.most == 1)
        #expect(Set(await probe.asked) == ["a", "b", "c"])
    }

    /// iPhone увёл приложение на сотовую, но Wi-Fi подключён: новинки качаются через него.
    @Test func connectedWiFiIsEnough() async {
        let probe = await run(news: 6, isMobile: true, isWiFi: true, count: 3)
        #expect(await probe.most == 3)
    }

    /// Первый же отказ останавливает новинки: спрашивают только те, кто уже был в пути.
    @Test func refusalStopsNews() async {
        let probe = await run(news: 12, count: 12, limit: .seconds(2), error: .ipBlocked("not a bot"))
        #expect(await probe.asked.count <= DownloadPace.together)
    }

    /// «Докачать всё» после отказа не перебирает остальные ролики по одному.
    @Test func refusalStopsAskedToo() async {
        let probe = await run(news: 0, asked: (0..<10).map { "a\($0)" }, count: 10, limit: .seconds(2), error: .ipBlocked("not a bot"))
        #expect(await probe.asked.count <= DownloadPace.together + 1)
    }

    @Test func paceBacksOffAndRecovers() {
        var pace = DownloadPace()
        let now = Date()
        #expect(pace.limit(isNews: true, isFree: true, now: now) == 3 && pace.limit(isNews: false, isFree: true, now: now) == 4)
        #expect(pace.limit(isNews: true, isFree: false, now: now) == 1)
        for _ in 0..<3 { pace.refused(now: now) } // три соседних отказа — один повод остановиться
        #expect(pace.pausedUntil == now.addingTimeInterval(600))
        #expect(pace.limit(isNews: true, isFree: true, now: now) == 0 && pace.limit(isNews: false, isFree: true, now: now) == 0)
        let later = now.addingTimeInterval(601)
        #expect(pace.limit(isNews: true, isFree: true, now: later) == 1)
        pace.refused(now: later)
        #expect(pace.pausedUntil == later.addingTimeInterval(1200))
        // Просьбы человека тоже ждут, но раз в десять минут одна проверяет, не отпустило ли.
        #expect(pace.limit(isNews: false, isFree: true, now: later.addingTimeInterval(599)) == 0)
        #expect(pace.limit(isNews: false, isFree: true, now: later.addingTimeInterval(601)) == 1)
        pace.succeeded(); pace.succeeded()
        #expect(pace.limit(isNews: true, isFree: true, now: later.addingTimeInterval(1201)) == 3)
    }

    @Test func manyFailuresInARowLookLikeARefusal() {
        var pace = DownloadPace()
        for _ in 0..<3 { pace.failed() }
        #expect(pace.pausedUntil == nil)
        pace.succeeded()
        for _ in 0..<4 { pace.failed() }
        #expect(pace.pausedUntil != nil)
    }

    @Test func addressesAreAskedInTurn() {
        var pace = DownloadPace()
        let now = Date()
        #expect((0..<3).map { _ in pace.addressTurn(now: now) } == [0, 1.5, 3])
    }

    @Test func lostNetworkIsNotARefusal() {
        #expect(DownloadPace.isLostNetwork(URLError(.notConnectedToInternet)) && DownloadPace.isLostNetwork(CancellationError()))
        #expect(!DownloadPace.isLostNetwork(URLError(.badServerResponse)))
        #expect(DownloadPace.isRefusal(APIError.httpError(429)) && !DownloadPace.isRefusal(APIError.unavailable("")))
    }
}
