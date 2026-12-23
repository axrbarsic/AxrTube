import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

private actor WatchRequestGate {
    private var entered = false
    private var arrivals: [CheckedContinuation<Void, Never>] = []
    private var held: CheckedContinuation<Void, Never>?
    func hold() async {
        entered = true
        for waiter in arrivals { waiter.resume() }
        arrivals = []
        await withCheckedContinuation { held = $0 }
    }
    func wait() async {
        if !entered { await withCheckedContinuation { arrivals.append($0) } }
    }
    func release() { held?.resume(); held = nil }
}

private actor WatchRemoteFixture: SavedWatchLaterRemote {
    var entries: Set<String>
    var calls: [String] = []
    var pages: [String: VideoGroup] = [:]
    var failedPage: String?
    var ambiguous = false
    var gate: WatchRequestGate?
    init(entries: Set<String> = []) { self.entries = entries }
    func applyAuthSnapshot(_ snapshot: AuthSessionSnapshot) async {}
    func setGate(_ value: WatchRequestGate) { gate = value }
    func failAfterApplying() { ambiguous = true }
    func failPage(_ key: String) { failedPage = key }
    func setPage(_ key: String, _ ids: [String], _ next: String?) {
        pages[key] = VideoGroup(videos: ids.map { Video(id: $0, title: $0, channelTitle: "") }, nextPageToken: next)
    }
    func fetchWatchLaterPage(continuationToken: String?, expectedAuthGeneration: UInt64) async throws -> VideoGroup {
        let key = continuationToken ?? "first"
        calls.append("page:" + key)
        if failedPage == key { failedPage = nil; throw URLError(.notConnectedToInternet) }
        return pages[key] ?? VideoGroup()
    }
    func watchLaterContains(videoId: String, expectedAuthGeneration: UInt64) async throws -> Bool {
        calls.append("contains:" + videoId)
        return entries.contains(videoId)
    }
    func addToWatchLater(videoId: String, expectedAuthGeneration: UInt64) async throws { try await set(videoId, true, expectedAuthGeneration) }
    func removeFromWatchLater(videoId: String, expectedAuthGeneration: UInt64) async throws { try await set(videoId, false, expectedAuthGeneration) }
    private func set(_ id: String, _ value: Bool, _ gen: UInt64) async throws {
        calls.append((value ? "+" : "-") + id + ":" + String(gen))
        if let gate { self.gate = nil; await gate.hold() }
        if value { entries.insert(id) } else { entries.remove(id) }
        if ambiguous { ambiguous = false; throw URLError(.networkConnectionLost) }
    }
}

@MainActor
@Suite("Ordered, account-scoped Watch Later metadata and last-write intent")
struct SavedWatchLaterStateTests {
    @MainActor private final class Session {
        var snapshot = AuthSessionSnapshot(generation: 1, phase: .signedIn, accessToken: "fixture", sapisid: nil)
        func setup(_ remote: WatchRemoteFixture) -> SavedWatchLaterState {
            let state = SavedWatchLaterState()
            state.remote = remote; state.auth = { self.snapshot }; state.activate(snapshot)
            return state
        }
    }
    private let video = Video(id: "v", title: "Example", channelTitle: "")

    @Test func lastOfRapidOppositeIntentsWinsInEitherDirection() async {
        for initial in [true, false] {
            let session = Session(), remote = WatchRemoteFixture(entries: initial ? ["v"] : [])
            let state = session.setup(remote), gate = WatchRequestGate()
            await remote.setGate(gate)
            state.request("v", video: initial ? nil : video)
            await gate.wait()
            // Five rapid clicks while the *first* request is still in flight.
            for n in 0..<5 { state.request("v", video: ((n % 2 == 0) == initial) ? video : nil) }
            await gate.release(); await state.waitForMutation("v")
            #expect((await remote.entries).contains("v") == initial)
            #expect(state.videos.contains { $0.id == "v" } == initial)
            let mutations = (await remote.calls).filter { $0.hasPrefix("+") || $0.hasPrefix("-") }
            #expect(mutations == (initial ? ["-v:1", "+v:1"] : ["+v:1", "-v:1"]))
            #expect(state.error == nil)
        }
    }

    @Test func ambiguousSuccessRechecksMembershipBeforeRetryAndDoesNotDuplicate() async {
        let remote = WatchRemoteFixture(), state = Session().setup(remote)
        await remote.failAfterApplying()
        state.request("v", video: video)
        await state.waitForMutation("v")
        #expect(state.error != nil && state.videos.isEmpty)
        state.retryFailed(); await state.waitForMutation("v")
        #expect(state.error == nil && state.videos.map(\.id) == ["v"])
        #expect(await remote.calls == ["contains:v", "+v:1", "contains:v"])
    }

    @Test func logoutOrSwitchRejectsLateCompletionAndDoesNotReplayUnderNewAccount() async {
        for signedIn in [false, true] {
            let session = Session(), remote = WatchRemoteFixture(), gate = WatchRequestGate()
            let state = session.setup(remote)
            await remote.setGate(gate)
            state.request("v", video: video)
            let old = state.workers["v"]?.task
            await gate.wait()
            session.snapshot = signedIn ? .init(generation: 2, phase: .signedIn, accessToken: "second-fixture", sapisid: nil) : .signedOut(generation: 2)
            state.activate(session.snapshot)
            await gate.release(); await old?.value
            #expect(state.videos.isEmpty && state.desired.isEmpty)
            #expect(await remote.calls == ["contains:v", "+v:1"])
        }
    }

    @Test func laterPagesStayOrderedRetrySameCursorAndNeverFetchMedia() async {
        let remote = WatchRemoteFixture(), state = Session().setup(remote)
        await remote.setPage("first", ["b", "a", "a"], "next")
        await remote.setPage("next", ["a", "d", "c"], "third")
        await remote.setPage("third", ["e"], nil)
        await state.sync()
        #expect(state.videos.map(\.id) == ["b", "a"] && state.hasMore)
        #expect(await remote.calls == ["page:first"])
        await remote.failPage("next"); await state.loadMore()
        #expect(state.error != nil && state.videos.map(\.id) == ["b", "a"] && state.hasMore)
        await state.retry()
        #expect(state.videos.map(\.id) == ["b", "a", "d", "c"])
        await state.loadMore()
        #expect(state.videos.map(\.id) == ["b", "a", "d", "c", "e"] && !state.hasMore)
        #expect(await remote.calls == ["page:first", "page:next", "page:next", "page:third"])
    }

    @Test func cycleStopsAndUnseenLaterRowIsNotFalselyAdded() async {
        let remote = WatchRemoteFixture(entries: ["v"]), state = Session().setup(remote)
        await remote.setPage("first", ["a"], "x")
        await remote.setPage("x", ["b"], "x")
        await state.sync()
        state.request("v", video: video); await state.waitForMutation("v")
        await state.loadMore(); await state.loadMore()
        #expect(!state.hasMore && state.error != nil)
        #expect(Set(state.videos.map(\.id)) == ["a", "b", "v"])
        #expect(await remote.calls == ["page:first", "contains:v", "page:x"])
    }
    @Test func combinedRemoveThenResaveWhileRemovalIsOnWireRestoresPhoneAndServer() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "axr-save-intent-tests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let cache = StreamSegmentCache(root: root.appendingPathComponent("cache"))
        let library = PinnedStreamLibrary(fileURL: root.appendingPathComponent("pins.json"), cache: cache)
        let remote = WatchRemoteFixture(entries: ["v"]), state = Session().setup(remote)
        let service = SavedStreamService(library: library, defaults: defaults, remoteState: state)
        _ = await library.pin(video, progress: 0, isComplete: false)
        let gate = WatchRequestGate()
        await remote.setGate(gate)
        service.remove("v"); await gate.wait()
        service.save(video, audioOnly: false)
        await service.waitForLocalOperation("v")
        await gate.release(); await state.waitForMutation("v")
        #expect(library.entry("v") != nil && state.videos.map(\.id) == ["v"])
        #expect(await remote.calls == ["contains:v", "-v:1", "+v:1"])
    }

    @Test func metadataPagingNeverPinsMoreThanFirstEightOrPinsExcludedRows() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "axr-pin-limits-tests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let cache = StreamSegmentCache(root: root.appendingPathComponent("cache"))
        let library = PinnedStreamLibrary(fileURL: root.appendingPathComponent("pins.json"), cache: cache)
        defaults.set(["3"], forKey: "axr.savedStreams.explicitlyRemoved")
        let remote = WatchRemoteFixture(), state = Session().setup(remote)
        let settings: AppSettings = { var s = AppSettings(); s.watchLaterAutoDownload = true; return s }()
        let service = SavedStreamService(library: library, defaults: defaults, settings: { settings }, remoteState: state)
        await remote.setPage("first", (1...12).map(String.init), "more")
        await remote.setPage("more", (13...26).map(String.init), nil)
        await service.syncWatchLater(); await service.loadMoreWatchLater()
        #expect(service.watchLater.map(\.id) == (1...26).map(String.init))
        #expect(Set(library.entries.map(\.videoId)) == Set(["1","2","4","5","6","7","8"]))
        #expect(await remote.calls == ["page:first", "page:more"])
    }

}
