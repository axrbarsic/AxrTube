import Foundation

/// Открытая лента канала: последние 15 роликов с точной датой, без входа в аккаунт.
public struct ChannelFeed: Sendable {
    public internal(set) var title: String?
    public package(set) var videos: [Video] = []
    /// Пришла ли лента целиком. Обрыв или страница ошибки не должны вытеснить
    /// прежний хороший список.
    package internal(set) var isWhole = false

    package init(title: String?, videos: [Video]) {
        (self.title, self.videos) = (title, videos)
    }

    /// Всё, что удалось прочитать, даже если лента оборвана.
    public init(reading data: Data, channel: String) {
        let reader = AtomReader(channel: channel)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        let finished = parser.parse()
        self = reader.feed
        isWhole = finished && reader.isAtom && reader.entries == videos.count
    }

    /// Только целая лента, иначе ошибка.
    package static func whole(_ data: Data, channel: String) throws -> ChannelFeed {
        let feed = ChannelFeed(reading: data, channel: channel)
        guard feed.isWhole else { throw LocalSubscriptionFeedIssue.invalidFeed }
        return feed
    }

    // MARK: Адреса

    package enum Kind: CaseIterable, Sendable {
        case uploads, channel, shorts
    }

    /// Номер канала «UC…» превращается в номер списка: «UU…» — все ролики,
    /// «UUSH…» — только Shorts (YouTube этого не обещает, поэтому список необязательный).
    package static func address(_ channel: String, _ kind: Kind = .uploads) -> URL {
        let own = channel.hasPrefix("UC") ? channel.dropFirst(2) : nil
        let query = switch kind {
        case .uploads: URLQueryItem(name: "playlist_id", value: own.map { "UU" + $0 } ?? channel)
        case .shorts: URLQueryItem(name: "playlist_id", value: own.map { "UUSH" + $0 } ?? channel)
        case .channel: URLQueryItem(name: "channel_id", value: channel)
        }
        return URL(string: "https://www.youtube.com/feeds/videos.xml")!.appending(queryItems: [query])
    }
}

private final class AtomReader: NSObject, XMLParserDelegate {
    private let channel: String
    private(set) var feed = ChannelFeed(title: nil, videos: [])
    private(set) var isAtom = false
    private(set) var entries = 0

    private var path: [String] = []
    private var text = ""
    private var fields: [String: String] = [:]

    init(channel: String) {
        self.channel = channel
    }

    func parser(_: XMLParser, didStartElement name: String, namespaceURI _: String?,
                qualifiedName _: String?, attributes: [String: String]) {
        if path.isEmpty { isAtom = name == "feed" && attributes["xmlns"] == "http://www.w3.org/2005/Atom" }
        path.append(name)
        text = ""
        switch name {
        case "entry": (fields, entries) = ([:], entries + 1)
        case "media:thumbnail": fields["picture"] = attributes["url"]
        case "media:statistics": fields["views"] = attributes["views"]
        default: break
        }
    }

    func parser(_: XMLParser, foundCharacters part: String) {
        text += part
    }

    func parser(_: XMLParser, didEndElement name: String, namespaceURI _: String?, qualifiedName _: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch path.joined(separator: "/") {
        case "feed/author/name": feed.title = value
        case "feed/entry/author/name": fields["author"] = value
        case "feed/entry/yt:videoId", "feed/entry/title", "feed/entry/published": fields[name] = value
        case "feed/entry": if let video { feed.videos.append(video) }
        default: break
        }
        path.removeLast()
        text = ""
    }

    private var video: Video? {
        guard let id = fields["yt:videoId"], !id.isEmpty else { return nil }
        return Video(
            id: id, title: fields["title"] ?? "", channelTitle: fields["author"] ?? feed.title ?? "", channelId: channel,
            thumbnailURL: fields["picture"].flatMap(URL.init(string:)), viewCount: fields["views"].flatMap(Int.init),
            publishedAt: fields["published"].flatMap { try? Date($0, strategy: .iso8601) }
        )
    }
}
