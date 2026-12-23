/// Звуковая дорожка ролика: оригинал или перевод.
public struct AudioTrack: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let languageCode: String
    public let isOriginal: Bool
    /// Метка перевода в плейлисте YouTube. У оригинала её может не быть, и тогда
    /// подходят варианты без метки.
    public let contentID: String?

    public init(id: String, name: String, languageCode: String, isOriginal: Bool, contentID: String? = nil) {
        (self.id, self.name, self.languageCode) = (id, name, languageCode)
        (self.isOriginal, self.contentID) = (isOriginal, contentID)
    }
}
