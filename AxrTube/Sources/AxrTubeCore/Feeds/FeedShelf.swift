import Foundation
import os

/// Последние показанные ленты на диске. С ними приложение открывается сразу, а не ждёт ответа YouTube:
/// при плохой связи видно то, что было в прошлый раз.
///
/// Ленты принадлежат вошедшему: при входе и выходе всё стирается, а опоздавшая запись прошлого
/// владельца отбрасывается по номеру `epoch`.
public final class FeedShelf: Sendable {
    public static let shared = FeedShelf(root: .applicationSupportDirectory.appending(path: "AxrFeeds", directoryHint: .isDirectory))

    /// Чья лента. У вошедшего без действующего ключа ответ YouTube гостевой, и сохранять его нельзя.
    struct Owner: Equatable, Sendable {
        let name: String
        let canSave: Bool
        /// Вход есть, а ключ ещё обновляется.
        var awaitsKey: Bool { !canSave }

        init(_ snapshot: AuthSessionSnapshot) {
            let hasKey = snapshot.accessToken != nil
            name = hasKey || snapshot.isSignedIn || snapshot.phase == .signedIn ? "account" : "guest"
            canSave = hasKey || name == "guest"
        }
    }

    private static let limit = 60
    private let root: URL
    private let queue = DispatchQueue(label: "axr.feed-shelf", qos: .userInitiated)
    private let epoch = OSAllocatedUnfairLock(initialState: 0)

    init(root: URL) { self.root = root }

    var currentEpoch: Int { epoch.withLock { $0 } }

    private func file(_ feed: String, _ owner: Owner) -> URL { root.appending(path: "\(owner.name)-\(feed).json") }

    func videos(_ feed: String, of owner: Owner) async -> [Video] {
        let started = currentEpoch, file = file(feed, owner)
        let found = await withCheckedContinuation { done in
            queue.async {
                done.resume(returning: (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Video].self, from: $0) } ?? [])
            }
        }
        return started == currentEpoch ? found : []
    }

    /// Пустая лента стирает прежнюю. `epoch` берётся до запроса к сети.
    func save(_ videos: [Video], as feed: String, of owner: Owner, epoch started: Int) {
        guard owner.canSave else { return }
        // Признак «фильм» не записывается, поэтому фильмы прошли бы мимо переключателя в настройках.
        let kept = videos.lazy.filter { !$0.isMovie }.prefix(Self.limit).map { video in
            var video = video
            (video.notInterestedToken, video.dontLikeToken, video.hideChannelToken) = (nil, nil, nil)
            return video
        }
        let list = Array(kept), file = file(feed, owner)
        queue.async { [self] in
            guard started == currentEpoch else { return }
            guard !list.isEmpty, let data = try? JSONEncoder().encode(list) else {
                try? FileManager.default.removeItem(at: file)
                return
            }
            var folder = root
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            try? data.write(to: file, options: .atomic)
        }
    }

    func forget(_ feed: String, of owner: Owner) {
        let file = file(feed, owner)
        queue.async { try? FileManager.default.removeItem(at: file) }
    }

    /// Вошли или вышли: ленты прежнего владельца больше не нужны.
    public func forgetEverything() {
        epoch.withLock { $0 += 1 }
        queue.async { [root] in try? FileManager.default.removeItem(at: root) }
    }
}
