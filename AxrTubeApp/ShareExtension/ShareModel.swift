import Foundation
import Observation
import UniformTypeIdentifiers
import AxrTubeCore

/// Находит в присланном ролик или канал и передаёт просьбу приложению через общую папку.
@MainActor @Observable
final class ShareModel {
    enum Content { case searching, nothing, video(String), feed(String) }

    private(set) var content = Content.searching
    private(set) var done: Set<ShareIntentInbox.Kind> = []
    private(set) var note: String?
    @ObservationIgnored private weak var context: NSExtensionContext?

    init(context: NSExtensionContext?) { self.context = context }

    // MARK: - Что прислали

    func search() async {
        guard case .searching = content else { return }
        var links: [URL] = []
        for item in context?.inputItems as? [NSExtensionItem] ?? [] {
            for file in item.attachments ?? [] {
                if let link = await link(in: file), !links.contains(link) { links.append(link) }
            }
        }
        if let id = links.lazy.compactMap(Self.videoID).first {
            content = .video(id)
        } else if let feed = links.lazy.compactMap(ShareIntentInbox.canonicalRSSFeedURL).first {
            content = .feed(feed.absoluteString)
        } else {
            // Короткая или чужая ссылка может вести на ролик.
            for link in links.prefix(4) {
                let id = await URLVideoResolver().resolve(url: link)
                guard !Task.isCancelled else { return }
                if let id { return content = .video(id) }
            }
            content = .nothing
        }
    }

    private static func videoID(in link: URL) -> String? {
        guard link.user() == nil, link.port == nil, let id = YouTubeLinkHandler.videoID(from: link),
              ShareIntentInbox.isValidVideoID(id) else { return nil }
        return id
    }

    private func link(in file: NSItemProvider) async -> URL? {
        for type in [UTType.url, .plainText] where file.hasItemConformingToTypeIdentifier(type.identifier) {
            let item = try? await file.loadItem(forTypeIdentifier: type.identifier)
            if let link = item as? URL { return link }
            if let text = item as? String, let link = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) { return link }
        }
        return nil
    }

    // MARK: - Кнопки

    func send(_ kind: ShareIntentInbox.Kind, _ value: String) {
        do {
            let intent = try ShareIntentInbox.shared().submit(kind, value: value)
            done.insert(kind)
            AxrHaptics.shared.perform(.operationSucceeded)
            guard kind == .openVideo else { return note = "Появится, когда вы откроете AxrTube." }
            note = "Откройте AxrTube, ролик начнётся сам."
            // Не всякое приложение разрешает открыть другое. Тогда просьба дождётся запуска.
            context?.open(URL(string: "\(AppLink.scheme)://share/\(intent.id.uuidString)")!) { [weak self] isOpen in
                if isOpen { Task { @MainActor in self?.close() } }
            }
        } catch {
            AxrHaptics.shared.perform(.operationFailed)
            note = "Не удалось передать в AxrTube. Попробуйте ещё раз."
        }
    }

    func close() {
        if done.isEmpty {
            context?.cancelRequest(withError: CocoaError(.userCancelled))
        } else {
            context?.completeRequest(returningItems: nil)
        }
    }
}
