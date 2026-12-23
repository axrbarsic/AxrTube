import Foundation

/// Под этим именем приложение пишет в журнал системы.
package let appSubsystem = Bundle.main.bundleIdentifier ?? "axrtube"

public extension Notification.Name {
    /// Убрать ролик из открытых лент; `userInfo["videoId"]`.
    static let hideVideoFromFeed = Notification.Name("axr.feed.hideVideo")
    /// Убрать все ролики канала; `userInfo["channelId"]`.
    static let hideChannelFromFeed = Notification.Name("axr.feed.hideChannel")
}
