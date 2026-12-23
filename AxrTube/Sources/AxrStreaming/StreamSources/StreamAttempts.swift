import Foundation

/// Какие источники уже подвели на этом ролике.
///
/// Первый отказ не закрывает источник: адреса могли устареть, а новые
/// проверяются до установки. Второй отказ подряд закрывает его, поэтому поиск
/// всегда заканчивается. Источник, который успел поиграть, считается рабочим.
public struct StreamAttempts: Sendable {
    /// Столько секунд игры доказывают, что источник был исправен.
    static let provenPlayback: TimeInterval = 30

    private var failures: [ResolvedStream.Key: Int] = [:]
    private var searches = 0

    public init() {}

    /// `strict` — для AirPlay: телефон не видит, почему отказал приёмник,
    /// и повторная проверка с телефона его не оправдывает.
    public func excluded(strict: Bool = false) -> Set<ResolvedStream.Key> {
        Set(failures.filter { $0.value >= (strict ? 1 : 2) }.keys)
    }

    /// Поиск не бесконечен, даже если источники отказывают по очереди.
    public var canSearch: Bool { searches < 8 }

    public mutating func beginSearch() { searches += 1 }

    public mutating func failed(_ key: ResolvedStream.Key, playedFor seconds: TimeInterval) {
        let proven = seconds >= Self.provenPlayback
        if proven { searches = 0 }
        failures[key] = proven ? 1 : failures[key, default: 0] + 1
    }
}
