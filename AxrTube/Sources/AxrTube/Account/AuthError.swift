import Foundation

public enum AuthError: LocalizedError {
    case notSignedIn, declined, revoked, badAnswer, stillSaved
    /// Ответы, при которых вход продолжается. Наружу они не выходят.
    case waitingForApproval, askingTooOften, codeExpired

    public var errorDescription: String? {
        switch self {
        case .notSignedIn: "Вы не вошли в аккаунт."
        case .declined: "Вход отклонён на странице Google."
        case .revoked: "Google отозвал вход. Войдите ещё раз."
        case .badAnswer: "Google ответил не так, как ожидалось. Попробуйте позже."
        case .stillSaved: "Не удалось стереть сохранённый вход. Попробуйте выйти ещё раз."
        case .waitingForApproval, .askingTooOften: "Вход ещё не подтверждён."
        case .codeExpired: "Срок действия кода истёк."
        }
    }
}
