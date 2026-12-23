import Foundation

extension Notification.Name {
    /// Открыть канал в видимой вкладке; `userInfo["channelId"]`.
    static let openChannel = Notification.Name("axr.open.channel")
    /// Открыть поиск в видимой вкладке.
    static let navigateToSearch = Notification.Name("axr.open.search")
}
