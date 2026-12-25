import AxrModels
import AxrNetwork
import Foundation
import os

private let log = AppLog(category: "Text")

/// Откуда брать текст ролика. Сначала панель стенограммы сайта; прямой адрес субтитров нужен,
/// только если в панели пусто, и спрашивается со своей паузой: лишние запросы к нему продлевают запрет.
public final class CaptionSource: Sendable {
    public static let shared = CaptionSource(panel: CaptionGate(saved: SavedValue("axr.captions.panel.v1")), direct: .shared)

    private let panel, direct: CaptionGate
    private let session: TrafficSession
    private let paused = OSAllocatedUnfairLock<Date?>(initialState: nil)

    package init(panel: CaptionGate, direct: CaptionGate, session: TrafficSession = .shared) {
        (self.panel, self.direct, self.session) = (panel, direct, session)
    }

    /// Когда пробовать снова, если последний отказ был просьбой подождать.
    public var pausedUntil: Date? { paused.withLock { $0.flatMap { $0 > .now ? $0 : nil } } }

    public func allowOnce() {
        panel.allowOnce()
        direct.allowOnce()
    }

    public func cues(_ url: URL) async throws -> [CaptionCue] { WebVTT.cues(in: try await text(url)) }

    /// Текст в виде WebVTT: так он и ложится на полку телефона.
    public func text(_ url: URL) async throws -> String {
        if url.isFileURL { return try String(contentsOf: url, encoding: .utf8) }
        do {
            let text = try await fromNetwork(url)
            paused.withLock { $0 = nil }
            return text
        } catch {
            paused.withLock { $0 = (error as? CaptionsPaused)?.until }
            throw error
        }
    }

    private func fromNetwork(_ url: URL) async throws -> String {
        if let (video, language) = Self.subject(url) {
            do {
                let cues = try await TranscriptPanel.load(video, language: language, session: session, gate: panel)
                if !cues.isEmpty { return WebVTT.text(cues) }
                log.notice("[text] в панели пусто, пробую прямой адрес")
            } catch let error as CaptionsPaused {
                // Просят подождать: второй адрес сейчас только усугубит.
                throw error
            } catch let error as URLError where error.code != .badServerResponse {
                throw error
            } catch {
                try Task.checkCancellation()
                log.error("[text] панель не ответила как обычно: \(String(describing: error))")
            }
        }
        var request = URLRequest(url: url)
        request.setValue("text/vtt, */*", forHTTPHeaderField: "Accept")
        return String(decoding: try await direct.data(for: request, session: session), as: UTF8.self)
    }

    /// Номер ролика и язык из адреса субтитров.
    static func subject(_ url: URL) -> (video: String, language: String)? {
        guard url.path().hasSuffix("/timedtext"), let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let video = items.first(where: { $0.name == "v" })?.value, let language = items.first(where: { $0.name == "lang" })?.value,
              !video.isEmpty, !language.isEmpty else { return nil }
        return (video, language)
    }
}
