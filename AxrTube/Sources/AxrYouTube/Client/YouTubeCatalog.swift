import Foundation

/// Лента, которую YouTube отдаёт страницами.
public enum YouTubeFeed: String, Sendable, CaseIterable {
    case subscriptions, history, shorts
    case music, gaming, news, live, sports
}

/// Каталог YouTube глазами экранов. Параметр `after` продолжает список с указанного
/// места, без него приходит начало. В тестах каталог подменяют.
public protocol YouTubeCatalog: AnyObject, Sendable {
    func applyAuthSnapshot(_ snapshot: AuthSessionSnapshot) async

    func homeShelves(after next: String?) async throws -> [VideoGroup]
    func page(of feed: YouTubeFeed, after next: String?) async throws -> VideoGroup

    func search(_ query: String, after next: String?, filter: SearchFilter) async throws -> VideoGroup
    func suggestions(for text: String) async throws -> [String]

    func followedChannels() async throws -> [Channel]
    func channel(_ id: String) async throws -> (channel: Channel, videos: VideoGroup)
    func channelVideos(_ id: String, after next: String?) async throws -> VideoGroup
    func channelAvatar(_ id: String) async throws -> URL?

    func playlists() async throws -> [PlaylistInfo]
    func playlistVideos(_ id: String, after next: String?) async throws -> VideoGroup

    /// День выхода ролика по UTC, если YouTube его назвал.
    func publicationDate(of id: String) async throws -> Date?
}

extension InnerTubeAPI: YouTubeCatalog {}
