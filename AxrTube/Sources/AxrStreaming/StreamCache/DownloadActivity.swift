import Foundation
import Observation

/// Чем занята очередь загрузок прямо сейчас. Сообщает загрузчик, показывает экран.
@MainActor @Observable
public final class DownloadActivity {
    public struct Now: Equatable, Sendable {
        public var running = 0
        public var bytesPerSecond = 0.0
        public var pausedUntil: Date?
        /// Сколько места не хватает на iPhone.
        public var missingSpace: Int64?
        /// Сколько роликов не далось несколько раз подряд.
        public var failing = 0
        public init() {}
    }

    public static let shared = DownloadActivity()

    public private(set) var now = Now()
    private var isOnline = true
    private var wifi = WiFiState.free
    /// Ролики, с которых начался нынешний заход: от них считается общий прогресс.
    private var batch: Set<String> = []

    public init() {}

    public func set(_ now: Now) { if self.now != now { self.now = now } }

    public func set(isOnline: Bool, wifi: WiFiState) {
        if self.isOnline != isOnline { self.isOnline = isOnline }
        if self.wifi != wifi { self.wifi = wifi }
    }

    /// Дополняет заход новыми роликами, а законченный забывает.
    public func follow(_ entries: [PinnedStream]) {
        let waiting = entries.lazy.filter { !$0.isComplete }.map(\.videoId)
        let updated = waiting.isEmpty ? [] : batch.union(waiting)
        if updated != batch { batch = updated }
    }

    public func overview(_ entries: [PinnedStream]) -> DownloadOverview? {
        DownloadOverview(entries.filter { !$0.isComplete || batch.contains($0.videoId) }, now: now, isOnline: isOnline, wifi: wifi)
    }
}

/// Общий ход загрузки словами и долей.
public struct DownloadOverview: Equatable, Sendable {
    public let ready: Int
    public let total: Int
    public let fraction: Double
    public let isMoving: Bool
    public let status: String

    public var waiting: Int { total - ready }

    /// `nil`, если докачивать нечего.
    init?(_ batch: [PinnedStream], now: DownloadActivity.Now, isOnline: Bool, wifi: WiFiState, date: Date = Date()) {
        let left = batch.filter { !$0.isComplete }
        guard !left.isEmpty else { return nil }
        (total, ready, isMoving) = (batch.count, batch.count - left.count, now.running > 0 && isOnline)
        let done = batch.reduce(0) { $0 + ($1.isComplete ? 1 : $1.progress.isFinite ? min(max($1.progress, 0), 0.99) : 0) }
        fraction = done / Double(batch.count)
        if !isOnline {
            status = "Ждёт сеть"
        } else if let missing = now.missingSpace {
            status = "Мало места: освободите ещё " + missing.formatted(.byteCount(style: .file))
        } else if now.running > 0 {
            let speed = now.bytesPerSecond >= 1000
                ? " · " + ByteCountFormatter.string(fromByteCount: Int64(now.bytesPerSecond), countStyle: .file) + "/с" : ""
            status = "Качается: \(now.running)" + speed
        } else if let until = now.pausedUntil, until > date {
            status = "Пауза до " + until.formatted(date: .omitted, time: .shortened) + ", YouTube просит подождать"
        } else if wifi != .free, left.allSatisfy(\.isFromNews) {
            status = switch wifi {
            case .saving: "В настройках этой сети включена экономия данных"
            case .hotspot: "Этот Wi-Fi раздаётся с телефона"
            default: "Нет связи по Wi-Fi"
            }
        } else if now.failing > 0 {
            status = "Не скачивается: \(now.failing). Попробую ещё раз"
        } else {
            status = "Ждёт очереди"
        }
    }
}
