#if os(iOS)
import NaturalLanguage
import SwiftUI
@preconcurrency import Translation

/// Перевод стенограммы на русский средствами iOS для экранов Flutter. Как и приложение на Swift, понимает английский.
@MainActor
public final class EmbeddedTranslator {
    private let desk = TranslationDesk()
    private var seat: UIViewController?
    private var last: Task<[String]?, Never>?

    public init() {}

    /// Столько же строк, сколько пришло; `nil`, если язык не подошёл или перевода на телефоне нет.
    public func translate(_ texts: [String]) async -> [String]? {
        guard Self.isEnglish(texts) else { return nil }
        // Служба системы ведёт один перевод за раз.
        let before = last
        let mine = Task { [desk] in
            _ = await before?.value
            guard takeSeat() else { return nil as [String]? }
            return await desk.translate(texts)
        }
        last = mine
        return await mine.value
    }

    private static func isEnglish(_ texts: [String]) -> Bool {
        NLLanguageRecognizer.dominantLanguage(for: texts.prefix(100).joined(separator: " ")) == .english
    }

    /// Система отдаёт переводчика только окну, которое есть на экране.
    private func takeSeat() -> Bool {
        if seat?.view.window != nil { return true }
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard let host = windows.first?.rootViewController else { return false }
        let fresh = UIHostingController(rootView: TranslationSeat(desk: desk))
        fresh.view.frame = .init(x: 0, y: 0, width: 1, height: 1)
        fresh.view.backgroundColor = .clear
        fresh.view.isUserInteractionEnabled = false
        host.addChild(fresh)
        host.view.insertSubview(fresh.view, at: 0)
        fresh.didMove(toParent: host)
        seat = fresh
        return true
    }
}

@MainActor @Observable
private final class TranslationDesk {
    private(set) var configuration: TranslationSession.Configuration?
    @ObservationIgnored private var texts: [String] = []
    @ObservationIgnored private var answer: CheckedContinuation<[String]?, Never>?
    /// От установки языка отказались: до перезапуска не переспрашиваем.
    @ObservationIgnored private var isRefused = false

    func translate(_ texts: [String]) async -> [String]? {
        let english = Locale.Language(identifier: "en"), russian = Locale.Language(identifier: "ru")
        guard !isRefused, await LanguageAvailability().status(from: english, to: russian) != .unsupported else { return nil }
        self.texts = texts
        return await withCheckedContinuation { answer in
            self.answer = answer
            configuration = .init(source: english, target: russian)
        }
    }

    func work(_ session: TranslationSession) async {
        guard answer != nil else { return }
        var ready = texts
        do {
            try await session.prepareTranslation()
            let requests = texts.enumerated().map { TranslationSession.Request(sourceText: $1, clientIdentifier: String($0)) }
            for try await one in session.translate(batch: requests) {
                if let index = one.clientIdentifier.flatMap(Int.init), ready.indices.contains(index) { ready[index] = one.targetText }
            }
            finish(ready)
        } catch {
            // Экран закрыли посреди перевода — это не отказ.
            isRefused = !(error is CancellationError) && !Task.isCancelled
            finish(nil)
        }
    }

    private func finish(_ texts: [String]?) {
        let answer = answer
        (self.answer, configuration) = (nil, nil)
        answer?.resume(returning: texts)
    }
}

private struct TranslationSeat: View {
    let desk: TranslationDesk

    var body: some View {
        Color.clear.translationTask(desk.configuration) { await desk.work($0) }
    }
}
#endif
