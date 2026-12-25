import AxrModels
import AxrNetwork
import Foundation
import os

private let log = AppLog(category: "Text")

/// YouTube попросил не спрашивать тексты до этого времени.
public struct CaptionsPaused: Error, Equatable, Sendable {
    public let until: Date
}

/// Единственная дверь к текстам YouTube. После ответа 429 отказ получит любой ролик, а частые повторы
/// его могут только продлить, поэтому дверь закрывается для всех сразу: сначала на 5 минут, потом вдвое дольше.
public final class CaptionGate: Sendable {
    public static let shared = CaptionGate(saved: SavedValue("axr.captions.gate.v1"))

    package struct State: Codable, Sendable {
        var until: Date?
        var pause: TimeInterval = 5 * 60
        var asked: Date?
    }

    private static let longestPause: TimeInterval = 60 * 60
    /// Чаще этого и нажатие «Повторить» не спрашивает YouTube.
    private static let tapInterval: TimeInterval = 30

    private let state: OSAllocatedUnfairLock<State>
    private let save: @Sendable (State) -> Void
    private let now: @Sendable () -> Date

    package init(saved: SavedValue<State>? = nil, now: @escaping @Sendable () -> Date = { Date() }) {
        nonisolated(unsafe) let saved = saved
        state = OSAllocatedUnfairLock(initialState: saved?.load() ?? State())
        save = { saved?.save($0) }
        self.now = now
    }

    /// До какого времени ждать; `nil` — можно спрашивать.
    public var closedUntil: Date? {
        let now = now()
        return state.withLock { $0.until.flatMap { $0 > now ? $0 : nil } }
    }

    /// Пользователь сам просит повторить: одна попытка разрешена раньше срока.
    public func allowOnce() {
        let now = now()
        state.withLock { state in
            guard state.asked.map({ now.timeIntervalSince($0) >= Self.tapInterval }) ?? true else { return }
            state.until = nil
        }
    }

    package func data(for request: URLRequest, session: TrafficSession) async throws -> Data {
        if let until = closedUntil { throw CaptionsPaused(until: until) }
        let began = now()
        state.withLock { $0.asked = began }
        let (data, response) = try await session.data(for: request, .transcript)
        switch (response as? HTTPURLResponse)?.statusCode ?? 200 {
        case 200..<300:
            // Успех, начатый до чужого отказа, дверь не открывает.
            let changed = state.withLock { state -> State? in
                let isClosedSince = state.until.map { $0 > began } ?? false, isFresh = state.until == nil && state.pause == State().pause
                guard !isClosedSince, !isFresh else { return nil }
                (state.until, state.pause) = (nil, State().pause)
                return state
            }
            if let changed { save(changed) }
            return data
        case 429: throw CaptionsPaused(until: close())
        default: throw URLError(.badServerResponse)
        }
    }

    private func close() -> Date {
        let now = now()
        let (until, closed) = state.withLock { state -> (Date, State?) in
            // Два запроса шли вместе: пауза считается один раз.
            if let until = state.until, until > now { return (until, nil) }
            let until = now + state.pause
            (state.until, state.pause) = (until, min(state.pause * 2, Self.longestPause))
            return (until, state)
        }
        if let closed {
            save(closed)
            log.error("[text] YouTube не отдаёт тексты, пауза \(Int(until.timeIntervalSince(now) / 60)) мин")
        }
        return until
    }
}
