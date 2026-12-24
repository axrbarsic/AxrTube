import Foundation

/// Ролик, каким его видят ленты, очередь и плеер.
public struct Video: Identifiable, Hashable, Codable, Sendable {
    /// Удалось ли узнать точную дату. Пока ответа нет, хранится `nil`.
    public enum PublicationDateStatus: String, Hashable, Codable, Sendable {
        case exact, unavailable
    }

    // Что это за ролик
    public let id: String
    public var title: String
    public var channelTitle: String
    public var channelId: String?
    public var channelAvatarURL: URL?
    public var description: String?
    public var thumbnailURL: URL?
    public var duration: TimeInterval?
    public var viewCount: Int?
    public var badges: [String]

    // Когда вышел
    public var publishedAt: Date?
    /// Подпись YouTube («2 года назад»). Показываем её, когда точной даты нет.
    public var publishedTimeText: String?
    public var publicationDateStatus: PublicationDateStatus?

    // Какого рода
    public var isLive: Bool
    public var isUpcoming: Bool
    public var isShort: Bool
    /// YouTube сам прислал вертикальное превью. Угадывать его адрес нельзя:
    /// для остальных Shorts по нему лежит чёрная картинка.
    public var hasPortraitThumbnail: Bool

    /// Фильм из каталога YouTube: платный, по подписке или с рекламой.
    /// Нужен только ленте, поэтому не записывается.
    public var isMovie = false

    // Где встретился
    /// Доля просмотренного, от 0 до 1.
    public var watchProgress: Double?
    public var playlistId: String?
    public var playlistIndex: Int?

    // Одноразовые коды отзывов: «Не интересует», «Не нравится», «Не рекомендовать канал»
    public var notInterestedToken: String?
    public var dontLikeToken: String?
    public var hideChannelToken: String?

    // Файл на этом устройстве. Живёт, пока открыт ролик, и не записывается.
    public var localFileURL: URL?
    public var localMediaKind: OfflineMediaKind?

    private enum CodingKeys: CodingKey {
        case id, title, channelTitle, channelId, channelAvatarURL, description, thumbnailURL, duration, viewCount, badges
        case publishedAt, publishedTimeText, publicationDateStatus
        case isLive, isUpcoming, isShort, hasPortraitThumbnail
        case watchProgress, playlistId, playlistIndex
        case notInterestedToken, dontLikeToken, hideChannelToken
    }

    public init(
        id: String, title: String, channelTitle: String, channelId: String? = nil,
        description: String? = nil, thumbnailURL: URL? = nil, duration: TimeInterval? = nil, viewCount: Int? = nil,
        publishedAt: Date? = nil, publishedTimeText: String? = nil, publicationDateStatus: PublicationDateStatus? = nil,
        isLive: Bool = false, isUpcoming: Bool = false, isShort: Bool = false, hasPortraitThumbnail: Bool = false,
        watchProgress: Double? = nil, playlistId: String? = nil, playlistIndex: Int? = nil, badges: [String] = [],
        notInterestedToken: String? = nil, dontLikeToken: String? = nil, hideChannelToken: String? = nil
    ) {
        (self.id, self.title, self.channelTitle, self.channelId) = (id, title, channelTitle, channelId)
        (self.description, self.thumbnailURL) = (description, thumbnailURL)
        (self.duration, self.viewCount, self.badges) = (duration, viewCount, badges)
        (self.publishedAt, self.publishedTimeText) = (publishedAt, publishedTimeText)
        self.publicationDateStatus = publicationDateStatus ?? publishedAt.map { _ in .exact }
        (self.isLive, self.isUpcoming, self.isShort) = (isLive, isUpcoming, isShort)
        self.hasPortraitThumbnail = hasPortraitThumbnail
        (self.watchProgress, self.playlistId, self.playlistIndex) = (watchProgress, playlistId, playlistIndex)
        (self.notInterestedToken, self.dontLikeToken) = (notInterestedToken, dontLikeToken)
        self.hideChannelToken = hideChannelToken
    }
}

public extension Video {
    var formattedDuration: String { duration.map(formatDuration) ?? "" }

    /// Готовые картинки YouTube. Большая есть не у всех роликов, две другие есть всегда.
    private func still(_ name: String) -> URL? { URL(string: "https://i.ytimg.com/vi/\(id)/\(name).jpg") }
    var sdThumbnailURL: URL? { still("sddefault") }
    var highQualityThumbnailURL: URL? { still("hqdefault") }
    var mqThumbnailURL: URL? { still("mqdefault") }

    /// Обложка карточки боевого режима: около 14 КБ. Большая сгодится, если уже лежит на телефоне.
    var combatCoverURLs: [URL] { [mqThumbnailURL, thumbnailURL].compactMap(\.self) }

    /// Чем заменить превью из ответа, если оно не загрузилось: от большего к меньшему.
    var thumbnailFallbackURLs: [URL] {
        [sdThumbnailURL, highQualityThumbnailURL, mqThumbnailURL].compactMap(\.self)
    }
}
