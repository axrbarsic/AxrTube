import AxrModels
import Foundation

/// Записывает в журнал отказы и долгие ответы сети. Адреса целиком не сохраняются.
enum TrafficJournal {
    private static let log = AppLog(category: "Traffic")
    private static let slow = Duration.seconds(10)

    static func watch<Answer>(_ url: URL?, _ purpose: TrafficPurpose, isWhole: Bool = true,
                              _ load: () async throws -> (Answer, URLResponse)) async throws -> (Answer, URLResponse) {
        let clock = ContinuousClock(), began = clock.now
        do {
            let answer = try await load()
            let code = (answer.1 as? HTTPURLResponse)?.statusCode ?? 200, spent = began.duration(to: clock.now)
            if let text = verdict(server(url), purpose, code: code, spent: isWhole ? spent : .zero) {
                code >= 400 && !isMinor(purpose) ? log.error(text) : log.notice(text)
            }
            return answer
        } catch {
            if let text = verdict(server(url), purpose, error: error) { log.notice(text) }
            throw error
        }
    }

    /// Нет обложки в таком размере — обычное дело.
    private static func isMinor(_ purpose: TrafficPurpose) -> Bool { purpose == .artwork || purpose == .thumbnail }

    static func verdict(_ server: String, _ purpose: TrafficPurpose, code: Int, spent: Duration) -> String? {
        // Так SponsorBlock отвечает о роликах без вставок.
        if purpose == .segments, code == 404 { return nil }
        if code >= 400 { return "\(purpose.rawValue) \(server): ответ \(code)" }
        guard spent >= slow else { return nil }
        return "\(purpose.rawValue) \(server): ответ через \(spent.components.seconds) с"
    }

    /// Отменённое — не поломка.
    static func verdict(_ server: String, _ purpose: TrafficPurpose, error: Error) -> String? {
        let problem = error as NSError
        if error is CancellationError || (problem.domain == NSURLErrorDomain && problem.code == NSURLErrorCancelled) { return nil }
        return "\(purpose.rawValue) \(server): \(problem.domain) \(problem.code)"
    }

    /// Без имени узла: у каждого куска потока оно своё, и одинаковые отказы не складывались бы.
    static func server(_ url: URL?) -> String {
        (url?.host() ?? "?").split(separator: ".").suffix(2).joined(separator: ".")
    }
}
