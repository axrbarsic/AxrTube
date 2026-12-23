import AxrYouTube
import Foundation
import AxrTubeCore

// MARK: - Вход по коду

extension AuthService {
    /// Показывает код и ждёт, пока его подтвердят. Прежний аккаунт работает, пока не готов новый.
    public func beginSignIn() {
        guard signingIn == nil else { return }
        error = nil
        signingIn = Task {
            do {
                let tokens = try await approvedTokens()
                (signingIn, activation) = (nil, nil)
                await finishSignIn(with: tokens)
            } catch {
                // Отменённый вход уже прибрал за собой `cancelSignIn`.
                guard !Task.isCancelled else { return }
                authLog.error("Вход не удался: \(String(describing: error))")
                (signingIn, activation, self.error) = (nil, nil, error)
                publish()
            }
        }
        publish()
    }

    public func cancelSignIn() {
        error = nil
        guard let signingIn else { return }
        signingIn.cancel()
        (self.signingIn, activation) = (nil, nil)
        publish()
    }

    private func approvedTokens() async throws -> GoogleAccountAPI.Tokens {
        let keys = await keys()
        // Просроченный код заменяется новым, пока открыт экран входа.
        while true {
            let code = try await retrying("код входа") { try await google.requestCode(keys) }
            try Task.checkCancellation()
            let deadline = Date.now + code.expiresIn
            activation = Activation(userCode: code.userCode, page: Self.page(for: code), expiresAt: deadline)
            if let tokens = try await tokens(for: code, keys, until: deadline) { return tokens }
        }
    }

    private func tokens(for code: GoogleAccountAPI.DeviceCode, _ keys: ClientCredentials,
                        until deadline: Date) async throws -> GoogleAccountAPI.Tokens? {
        var pause = code.interval ?? 5
        while deadline > .now {
            await wait(pause)
            try Task.checkCancellation()
            do {
                let tokens = try await google.tokens(for: code, keys)
                try Task.checkCancellation()
                return tokens
            } catch AuthError.askingTooOften {
                pause += 5
            } catch AuthError.codeExpired {
                return nil
            } catch AuthError.waitingForApproval {
            } catch is URLError {
                // Сеть пропала, пока подтверждали в браузере: код ещё действует.
            } catch APIError.httpError(500...) {}
        }
        return nil
    }

    /// Возвращение в приложение прерывает паузу, чтобы не ждать после подтверждения.
    private func wait(_ seconds: TimeInterval) async {
        let pause = Task { _ = try? await Task.sleep(for: .seconds(seconds)) }
        pauseBeforeAsking = pause
        await withTaskCancellationHandler { await pause.value } onCancel: { pause.cancel() }
        pauseBeforeAsking = nil
    }

    /// Страница Google, где код уже вписан.
    private static func page(for code: GoogleAccountAPI.DeviceCode) -> URL {
        let page = URL(string: code.verificationUrl) ?? URL(string: "https://www.google.com/device")!
        return page.appending(queryItems: [URLQueryItem(name: "user_code", value: code.userCode)])
    }
}
