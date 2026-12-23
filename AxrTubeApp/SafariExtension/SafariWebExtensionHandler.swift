import Foundation

/// Обязательный для Safari обработчик. Ролик открывает сам скрипт расширения
/// по ссылке приложения, поэтому здесь достаточно закрыть запрос.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        context.completeRequest(returningItems: [], completionHandler: nil)
    }
}
