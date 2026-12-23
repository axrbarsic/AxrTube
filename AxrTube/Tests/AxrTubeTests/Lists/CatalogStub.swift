import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore

/// Каталог YouTube для тестов. Страницы заданы по адресам: «history» — начало истории,
/// «history>A» — её продолжение по коду A.
@MainActor
final class CatalogStub: YouTubeCatalog {
    var pages: [String: VideoGroup] = [:]
    var failure: (any Error)?
    /// Ответ, который придёт с опозданием, даже если его уже не ждут.
    var delays: [String: Duration] = [:]
    var followed: [Channel] = []
    var avatars: [String: URL] = [:]
    var lists: [PlaylistInfo] = []
    var dates: [String: Date] = [:]
    var hints: [String: [String]] = [:]
    private(set) var asked: [String] = []

    private func reply<Value: Sendable>(_ address: String, _ value: Value) async throws -> Value {
        asked.append(address)
        let failure = failure
        if let delay = delays.removeValue(forKey: address) { await Task.detached { try? await Task.sleep(for: delay) }.value }
        if let failure { throw failure }
        return value
    }

    private func page(_ name: String, _ next: String?) async throws -> VideoGroup {
        let address = next.map { "\(name)>\($0)" } ?? name
        return try await reply(address, pages[address] ?? VideoGroup())
    }

    func applyAuthSnapshot(_ snapshot: AuthSessionSnapshot) async {}
    func homeShelves(after next: String?) async throws -> [VideoGroup] { [try await page("home", next)] }
    func page(of feed: YouTubeFeed, after next: String?) async throws -> VideoGroup { try await page(feed.rawValue, next) }
    func search(_ query: String, after next: String?, filter: SearchFilter) async throws -> VideoGroup {
        try await page("search:\(query)\(filter.isDefault ? "" : ":\(filter.sortOrder)")", next)
    }
    func suggestions(for text: String) async throws -> [String] { try await reply("hints:\(text)", hints[text] ?? []) }
    func followedChannels() async throws -> [Channel] { try await reply("followed", followed) }
    func channel(_ id: String) async throws -> (channel: Channel, videos: VideoGroup) {
        (Channel(id: id, title: "Канал \(id)"), try await page("channel:\(id)", nil))
    }
    func channelVideos(_ id: String, after next: String?) async throws -> VideoGroup { try await page("channel:\(id)", next) }
    func channelAvatar(_ id: String) async throws -> URL? { avatars[id] }
    func playlists() async throws -> [PlaylistInfo] { try await reply("playlists", lists) }
    func playlistVideos(_ id: String, after next: String?) async throws -> VideoGroup { try await page("playlist:\(id)", next) }
    func publicationDate(of id: String) async throws -> Date? { dates[id] }
}

extension VideoGroup {
    /// Страница из роликов с такими идентификаторами; Shorts начинаются с «s».
    static func of(_ ids: String..., next: String? = nil) -> VideoGroup {
        VideoGroup(videos: ids.map { .named($0) }, nextPageToken: next)
    }
}

extension Video {
    static func named(_ id: String, at seconds: Double? = nil) -> Video {
        Video(id: id, title: id, channelTitle: "Канал", publishedAt: seconds.map(Date.init(timeIntervalSince1970:)), isShort: id.hasPrefix("s"))
    }
}

extension AuthSessionSnapshot {
    static func entered(_ generation: UInt64) -> Self {
        .init(generation: generation, phase: .signedIn, accessToken: "ключ", sapisid: nil)
    }
}
