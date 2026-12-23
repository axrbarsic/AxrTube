import Foundation
import Observation
import AxrTubeCore

protocol SavedWatchLaterRemote: Sendable {
    func applyAuthSnapshot(_ snapshot: AuthSessionSnapshot) async
    func fetchWatchLaterPage(continuationToken: String?, expectedAuthGeneration: UInt64) async throws -> VideoGroup
    func watchLaterContains(videoId: String, expectedAuthGeneration: UInt64) async throws -> Bool
    func addToWatchLater(videoId: String, expectedAuthGeneration: UInt64) async throws
    func removeFromWatchLater(videoId: String, expectedAuthGeneration: UInt64) async throws
}
extension InnerTubeAPI: SavedWatchLaterRemote {}

/// Metadata only. No file/cache/download dependencies. Remote changes are
/// projected into this view only after the server/complete read confirms them.
@MainActor
@Observable
final class SavedWatchLaterState {
    struct Intent {
        let version: UInt64
        let video: Video? // nil = remove
    }
    private(set) var videos: [Video] = []
    private(set) var hasMore = false
    private(set) var loading = false
    private var pageError: Error?
    var error: Error? { pageError ?? mutationErrors.values.first }
    var remote: (any SavedWatchLaterRemote)?
    var auth: () -> AuthSessionSnapshot = { .signedOut(generation: 0) }
    private(set) var generation: UInt64?
    private var source: [Video] = []
    private var knownIDs: Set<String> = []
    private var next: String?
    private var consumedTokens: Set<String> = []
    private var pageTask: Task<Void, Never>?
    private var pageOperation: UUID?
    private var failedMore = false
    private var lastRefresh: Date?
    var desired: [String: Intent] = [:]
    var workers: [String: (id: UUID, task: Task<Void, Never>)] = [:]
    var mutationErrors: [String: Error] = [:]
    private var sequence: UInt64 = 0
    private var confirmed: [String: Intent] = [:]

    @discardableResult
    func activate(_ snapshot: AuthSessionSnapshot) -> Bool {
        guard generation != snapshot.generation else { return false }
        generation = snapshot.generation
        pageTask?.cancel(); pageTask = nil; pageOperation = nil
        workers.values.forEach { $0.task.cancel() }
        workers.removeAll(); desired.removeAll(); confirmed.removeAll(); mutationErrors.removeAll()
        pageError = nil; source = []; knownIDs = []; videos = []; hasMore = false
        consumedTokens = []; next = nil; failedMore = false; lastRefresh = nil; loading = false
        return true
    }

    func isCurrent(_ snapshot: AuthSessionSnapshot) -> Bool {
        let current = auth()
        return current.isSignedIn && snapshot.isSignedIn &&
            current.generation == snapshot.generation && generation == snapshot.generation
    }

    func nextVersion() -> UInt64 { sequence &+= 1; return sequence }

    func acknowledge(_ id: String, _ intent: Intent) {
        // Stamp confirmation, not submission: a page may have started while
        // this very request was in flight.
        confirmed[id] = Intent(version: nextVersion(), video: intent.video)
        lastRefresh = nil
        render()
    }

    private func render() {
        // Keep upstream order. Local inserts not yet in a page appear at the
        // top in confirmation order until the next fresh snapshot positions them.
        let inserted = confirmed.values.sorted { $0.version > $1.version }
            .compactMap(\.video).filter { !knownIDs.contains($0.id) }
        videos = inserted + source.filter { video in
            guard let change = confirmed[video.id] else { return true }
            return change.video != nil
        }
    }

    func sync(force: Bool = false) async {
        let snapshot = auth()
        activate(snapshot)
        guard isCurrent(snapshot) else { return }
        retryFailed()
        if let task = pageTask { await task.value; if !force { return } }
        guard isCurrent(snapshot) else { return }
        if !force, let lastRefresh, Date().timeIntervalSince(lastRefresh) < 120 { return }
        await loadPage(more: false)
    }

    func retry() async {
        retryFailed()
        if failedMore { await loadMore() } else { await sync(force: true) }
    }

    func loadMore() async {
        let snapshot = auth()
        activate(snapshot)
        guard isCurrent(snapshot), next != nil else { return }
        await loadPage(more: true)
    }

    private func loadPage(more: Bool) async {
        if let task = pageTask { await task.value; return }
        let snapshot = auth()
        guard isCurrent(snapshot), let remote else { return }
        let token = more ? next : nil
        if more && token == nil { return }
        let startVersion = sequence, operation = UUID()
        pageOperation = operation; loading = true
        let task = Task { @MainActor in
            defer {
                if self.pageOperation == operation {
                    self.loading = false; self.pageTask = nil; self.pageOperation = nil
                }
            }
            do {
                await remote.applyAuthSnapshot(snapshot)
                guard self.isCurrent(snapshot), !Task.isCancelled else { return }
                let group = try await remote.fetchWatchLaterPage(continuationToken: token, expectedAuthGeneration: snapshot.generation)
                guard self.isCurrent(snapshot), !Task.isCancelled else { return }
                if !more {
                    self.source = []; self.knownIDs = []; self.consumedTokens = []
                    self.confirmed = self.confirmed.filter { $0.value.version > startVersion }
                    self.lastRefresh = Date()
                }
                for video in group.videos where !video.id.isEmpty && self.knownIDs.insert(video.id).inserted {
                    self.source.append(video)
                }
                if let token { self.consumedTokens.insert(token) }
                self.pageError = nil; self.failedMore = false
                let following = group.nextPageToken.flatMap { $0.isEmpty ? nil : $0 }
                if let following, self.consumedTokens.contains(following) {
                    self.next = nil
                    self.pageError = APIError.unavailable("YouTube repeated a Watch Later page.")
                } else {
                    self.next = following
                }
                self.hasMore = self.next != nil
                self.render()
            } catch {
                guard self.isCurrent(snapshot), !Task.isCancelled else { return }
                self.pageError = error
                // A transient error does not advance the cursor or replace rows.
                self.failedMore = more
            }
        }
        pageTask = task
        await task.value
    }
}
