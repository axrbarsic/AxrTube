import Foundation

private let log = ViewModelLogger(category: "Retry")

/// Повторяет запрос при временных сбоях сети и перегрузке YouTube, каждый раз
/// выжидая вдвое дольше. Остальные ошибки и отмена уходят наверх сразу.
package func retrying<Value>(
    _ name: String = "запрос",
    attempts: Int = 3,
    pause: TimeInterval = 1,
    longestPause: TimeInterval = 10,
    isolation: isolated (any Actor)? = #isolation,
    _ work: () async throws -> Value
) async throws -> Value {
    var pause = pause, attempt = 1
    while true {
        do {
            return try await work()
        } catch {
            guard attempt < attempts, let reason = temporaryFailure(error) else { throw error }
            log.notice("\(name): \(reason), попытка \(attempt) из \(attempts), пауза \(pause) с")
        }
        try await Task.sleep(for: .seconds(pause))
        (pause, attempt) = (min(pause * 2, longestPause), attempt + 1)
    }
}

private func temporaryFailure(_ error: any Error) -> String? {
    switch error {
    case let error as URLError:
        let passing: Set<URLError.Code> = [
            .timedOut, .notConnectedToInternet, .networkConnectionLost,
            .cannotFindHost, .cannotConnectToHost, .secureConnectionFailed,
        ]
        return passing.contains(error.code) ? "сеть \(error.code.rawValue)" : nil
    case APIError.httpError(let status) where status == 408 || status == 429 || 500...599 ~= status:
        return "HTTP \(status)"
    default:
        return nil
    }
}
