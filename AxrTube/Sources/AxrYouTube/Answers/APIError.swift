import Foundation

/// Почему YouTube не выполнил запрос. Тексты видит пользователь.
public enum APIError: LocalizedError {
    case httpError(Int)
    case decodingError(String)
    case notAuthenticated
    case unavailable(String)
    case invalidURL(String)
    /// YouTube не доверяет адресу сети: VPN, прокси, слишком много запросов.
    case ipBlocked(String)
    case signInRequired
    case ageRestricted
    case regionRestricted(String)

    public var errorDescription: String? {
        switch self {
        case .httpError(let code): "Сервер ответил ошибкой \(code)."
        case .decodingError(let detail): "Непонятный ответ YouTube: \(detail)"
        case .invalidURL(let endpoint): "Неверный адрес запроса: \(endpoint)"
        case .unavailable(let reason), .regionRestricted(let reason): reason
        case .notAuthenticated: "Вы не вошли в аккаунт."
        case .signInRequired: "Чтобы посмотреть этот ролик, войдите в аккаунт."
        case .ageRestricted: "Ролик доступен только после проверки возраста."
        case .ipBlocked:
            "YouTube временно не пускает эту сеть. Выключите VPN, смените сервер или подождите несколько минут."
        }
    }
}

/// Отказ плеера → понятная причина. Статус `LOGIN_REQUIRED` YouTube присылает и для
/// роликов 18+, и при подозрении на бота, поэтому сначала смотрим на пояснение.
public enum PlayerPlayabilityFailureClassifier {
    public static func error(status: String, reason: String?) -> APIError {
        let status = status.uppercased(), shown = reason ?? "This video is unavailable (\(status))"
        let words = shown.lowercased().replacing("’", with: "'")
        func mentions(_ marks: String...) -> Bool { marks.contains(where: words.contains) }

        if status.hasPrefix("AGE_") || mentions("age-restricted", "age restricted", "age verification", "confirm your age", "18+") {
            return .ageRestricted
        }
        if mentions("not a bot", "confirm you're not", "confirm you are not", "automated ", "your ip", "ip address", "vpn", "proxy") {
            return .ipBlocked(shown)
        }
        if mentions("in your country", "in your region", "country restriction", "region restriction"), !mentions("sign in") {
            return .regionRestricted(shown)
        }
        return status == "LOGIN_REQUIRED" || mentions("sign in") ? .signInRequired : .unavailable(shown)
    }
}
