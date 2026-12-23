import Foundation
import os
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore

@MainActor @Suite("Подписка на канал")
struct SubscriptionTests {
    let known = KnownSubscriptions(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    let local = LocalSubscriptionStore(suiteName: UUID().uuidString)

    private func model() -> SubscriptionModel { SubscriptionModel(known: known, local: local) }

    nonisolated private static func answer(_ isSubscribed: Bool, channel: String = "UC1") -> YouTubeReplay.Reply {
        .init(body: Data("""
        {"transportControls":{"transportControlsRenderer":{"buttons":[{"button":{}},{"button":{"subscribeButtonRenderer":
        {"subscribed":\(isSubscribed),"channelId":"\(channel)"}}}]}}}
        """.utf8))
    }

    /// Ошибка, из-за которой у подписанного канала стояло «Подписаться».
    @Test func combatModeAsksAccountAndOnlyForFewFields() async throws {
        let requests = OSAllocatedUnfairLock(initialState: [URLRequest]())
        let replay = YouTubeReplay { request in requests.withLock { $0.append(request) }; return Self.answer(true) }
        let api = InnerTubeAPI(authToken: nil, session: replay.session(policy: .combat))
        let model = model()
        await model.open(channel: "UC1", video: "v", api: api, auth: .entered(1))
        #expect(model.isSubscribed == true && known["UC1"] == true)
        let request = try #require(requests.withLock { $0.first })
        #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
        #expect(request.url?.query()?.contains("fields=") == true)
    }

    @Test func failureLeavesUnknownOrLastKnown() async {
        let replay = YouTubeReplay { _ in .init(status: 500) }
        let api = InnerTubeAPI(authToken: nil, session: replay.session)
        let model = model()
        await model.open(channel: "UC1", video: "v", api: api, auth: .entered(1))
        #expect(model.isSubscribed == nil)
        known.remember(followed: ["UC1"])
        await model.open(channel: "UC1", video: "v", api: api, auth: .entered(1))
        #expect(model.isSubscribed == true)
    }

    @Test func freshAnswerCorrectsMemoryAndFillsChannel() async {
        known.remember(followed: ["UC1"])
        let replay = YouTubeReplay { _ in Self.answer(false) }
        let api = InnerTubeAPI(authToken: nil, session: replay.session)
        let model = model()
        await model.open(channel: nil, video: "v", api: api, auth: .entered(1))
        #expect(model.channelID == "UC1" && model.isSubscribed == false && known["UC1"] == false)
    }

    @Test func answerAboutAnotherAuthorIsIgnored() async {
        let replay = YouTubeReplay { _ in Self.answer(true, channel: "UC2") }
        let api = InnerTubeAPI(authToken: nil, session: replay.session)
        let model = model()
        await model.open(channel: "UC1", video: "v", api: api, auth: .entered(1))
        #expect(model.isSubscribed == nil && model.channelID == "UC1")
    }

    @Test func guestSubscribesOnDeviceWithoutNetwork() async throws {
        let replay = YouTubeReplay { _ in nil }
        let api = InnerTubeAPI(authToken: nil, session: replay.session)
        let model = model()
        await model.open(channel: "UC1", video: "v", api: api, auth: .signedOut(generation: 1))
        #expect(model.isSubscribed == false)
        #expect(try await model.toggle(title: "К", picture: nil, api: api, signedIn: false) == true)
        #expect(await local.isFollowing("UC1") && replay.requested.isEmpty)
    }
}
