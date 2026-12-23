import Foundation

/// Одно из условий поиска; первый вариант ничего не ограничивает.
public protocol SearchOption: CaseIterable, Hashable, Sendable {
    var label: String { get }
}

/// Условия поиска. YouTube принимает их одной строкой: это сообщение protobuf в base64.
/// Числа в перечислениях и номера полей заданы YouTube, ноль означает «не задано».
public struct SearchFilter: Sendable, Equatable {
    public enum SortOrder: Int, SearchOption {
        case relevance, rating, uploadDate, viewCount

        public var label: String { ["По актуальности", "По рейтингу", "По дате", "По просмотрам"][rawValue] }
    }

    public enum UploadDate: Int, SearchOption {
        case anytime, lastHour, today, thisWeek, thisMonth, thisYear

        public var label: String {
            ["За всё время", "За час", "Сегодня", "За неделю", "За месяц", "За год"][rawValue]
        }
    }

    public enum VideoType: Int, SearchOption {
        case any, video, channel, playlist, movie

        public var label: String { ["Любой", "Видео", "Канал", "Плейлист", "Фильм"][rawValue] }
    }

    public enum Duration: Int, SearchOption {
        case any, short, medium, long

        public var label: String {
            ["Любая", "До 4 минут", "От 4 до 20 минут", "Больше 20 минут"][rawValue]
        }
    }

    public var sortOrder: SortOrder
    public var uploadDate: UploadDate
    public var type: VideoType
    public var duration: Duration

    public init(sortOrder: SortOrder = .relevance, uploadDate: UploadDate = .anytime,
                type: VideoType = .any, duration: Duration = .any) {
        (self.sortOrder, self.uploadDate, self.type, self.duration) = (sortOrder, uploadDate, type, duration)
    }

    public static let `default` = SearchFilter()
    public var isDefault: Bool { self == .default }

    /// `nil`, когда условий нет.
    public func encodedParams() -> String? {
        let limits = Self.numbers([uploadDate.rawValue, type.rawValue, duration.rawValue])
        var message = Self.numbers([sortOrder.rawValue])
        if !limits.isEmpty { message += [2 << 3 | 2, UInt8(limits.count)] + limits }
        return message.isEmpty ? nil : Data(message).base64EncodedString()
    }

    /// Поля 1, 2, 3… с числами. Все они меньше 128 и занимают один байт.
    private static func numbers(_ values: [Int]) -> [UInt8] {
        values.enumerated().flatMap { index, value in
            value == 0 ? [] : [UInt8((index + 1) << 3), UInt8(value)]
        }
    }
}
