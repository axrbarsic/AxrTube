import AxrTubeCore
import Foundation

/// Помеха загрузкам, о которой стоит сказать пользователю.
enum DownloadWarning: Equatable {
    case space(missing: Int64)
    case newsPaused
    case failing(Int)

    var text: String {
        switch self {
        case .space(let missing):
            "На iPhone мало места, не могу скачать. Освободите ещё \(missing.formatted(.byteCount(style: .file)))"
        case .newsPaused: "На iPhone меньше 5 ГБ свободно: новинки подписок пока не скачиваются"
        case .failing(let count): "Не получается скачать роликов: \(count). Попробую ещё раз позже"
        }
    }

    fileprivate var key: String {
        switch self {
        case .space: "space"
        case .newsPaused: "news"
        case .failing: "failing"
        }
    }

    /// Как часто можно повторять одно и то же.
    fileprivate var interval: TimeInterval {
        switch self {
        case .space: 30 * 60
        case .newsPaused: 86_400
        case .failing: 3 * 3600
        }
    }
}

/// Помнит, о чём уже говорили, чтобы не надоедать. Память переживает перезапуск.
@MainActor
final class DownloadWarnings {
    private let shown: SavedValue<[String: Date]>

    init(defaults: UserDefaults = .standard) { shown = SavedValue("axr.downloads.warned.v1", in: defaults) }

    func shouldShow(_ warning: DownloadWarning, now: Date = Date()) -> Bool {
        var known = shown.load() ?? [:]
        if let last = known[warning.key], now.timeIntervalSince(last) < warning.interval { return false }
        known[warning.key] = now
        shown.save(known)
        return true
    }
}
