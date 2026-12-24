import Foundation

/// Где остановился каждый ролик. Запись лежит в файле, который заменяется
/// целиком, а копия в настройках нужна на случай его потери.
public actor VideoStateStore {
    public struct State: Codable, Equatable, Sendable {
        public var position: TimeInterval
        public var watchedFraction: Double
        public var duration: TimeInterval
        public var updatedAt: Date
        public var isCompleted: Bool

        public init(position: TimeInterval, watchedFraction: Double, duration: TimeInterval = 0,
                    updatedAt: Date = Date(), isCompleted: Bool = false) {
            (self.position, self.watchedFraction, self.duration) = (position, watchedFraction, duration)
            (self.updatedAt, self.isCompleted) = (updatedAt, isCompleted)
        }

        /// Первые версии записывали только место, долю и `timestamp`.
        private enum OldKeys: CodingKey { case timestamp }

        public init(from decoder: Decoder) throws {
            let saved = try decoder.container(keyedBy: CodingKeys.self)
            let old = try decoder.container(keyedBy: OldKeys.self)
            let fraction = try saved.decode(Double.self, forKey: .watchedFraction)
            self.init(
                position: try saved.decode(TimeInterval.self, forKey: .position),
                watchedFraction: fraction,
                duration: try saved.decodeIfPresent(TimeInterval.self, forKey: .duration) ?? 0,
                updatedAt: try saved.decodeIfPresent(Date.self, forKey: .updatedAt)
                    ?? old.decodeIfPresent(Date.self, forKey: .timestamp) ?? .distantPast,
                isCompleted: try saved.decodeIfPresent(Bool.self, forKey: .isCompleted)
                    ?? (fraction >= PlaybackPositionPolicy.completionFraction)
            )
        }
    }

    public static let shared = VideoStateStore(defaults: .standard, file: URL.applicationSupportDirectory
        .appending(path: "AxrTube/playback-positions.json"))

    private static let capacity = 1_000
    private let copy: SavedValue<[String: State]>
    private let file: URL?
    private var states: [String: State]

    private init(defaults: UserDefaults, file: URL?) {
        let copy = SavedValue<[String: State]>("axr_video_states", in: defaults)
        (self.copy, self.file) = (copy, file)
        let main = file.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String: State].self, from: $0) }
        states = main ?? copy.load() ?? [:]
    }

    /// Отдельное хранилище для тестов.
    package init(suiteName: String) {
        self.init(defaults: UserDefaults(suiteName: suiteName) ?? .standard, file: nil)
    }

    public func state(for videoId: String) -> State? { states[videoId] }

    /// Все начатые ролики разом.
    public func all() -> [String: State] { states }

    public func restoredPosition(for videoId: String, actualDuration: TimeInterval) -> TimeInterval {
        states[videoId].map {
            PlaybackPositionPolicy.restoredPosition(state: $0, actualDuration: actualDuration)
        } ?? 0
    }

    /// Начало ролика не запоминаем: это то же самое, что отсутствие записи.
    public func save(videoId: String, position: TimeInterval, duration: TimeInterval) {
        guard position.isFinite, duration.isFinite, duration > 0 else { return }
        let place = min(max(0, position), duration)
        states[videoId] = place < 1 ? nil : State(
            position: place, watchedFraction: place / duration, duration: duration,
            isCompleted: PlaybackPositionPolicy.isCompleted(position: place, duration: duration)
        )
        forgetOldest()
        write()
        NotificationCenter.default.post(name: .videoStateDidChange, object: videoId)
    }

    /// Замер по таймеру или при уходе в фон. В отличие от `save`, почти нулевое
    /// время здесь означает сбой маршрута, а не желание начать сначала.
    public func savePassiveCheckpoint(videoId: String, position: TimeInterval, duration: TimeInterval) {
        if position >= 1, duration >= 1 { save(videoId: videoId, position: position, duration: duration) }
    }

    public func clear(videoId: String) {
        states[videoId] = nil
        write()
        NotificationCenter.default.post(name: .videoStateDidChange, object: videoId)
    }

    private func forgetOldest() {
        let extra = states.count - Self.capacity
        guard extra > 0 else { return }
        for (id, _) in states.sorted(by: { $0.value.updatedAt < $1.value.updatedAt }).prefix(extra) { states[id] = nil }
    }

    /// Ошибка записи не должна мешать просмотру: останется прежний файл.
    private func write() {
        if let file, let data = try? JSONEncoder().encode(states) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        copy.save(states)
    }
}

public extension Notification.Name {
    /// Позиция ролика сохранена; `object` содержит идентификатор ролика.
    static let videoStateDidChange = Notification.Name("axr.videoStateDidChange")
}
