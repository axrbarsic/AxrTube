#if os(iOS)
import AxrTubeCore
import Observation
import UIKit

/// Складывает копию журнала в папку, которую выбрал пользователь, обычно в iCloud Drive:
/// оттуда её видно на Mac, даже когда iPhone далеко. Особая подпись для этого не нужна.
@MainActor @Observable
final class JournalCloud {
    static let shared = JournalCloud()

    /// Имя выбранной папки. `nil`, если копии выключены.
    private(set) var folderName: String?
    private(set) var isFailing = false

    @ObservationIgnored private let log = AppLog(category: "Journal")
    @ObservationIgnored private let bookmark = SavedValue<Data>("axr.journal.folder.v1")
    @ObservationIgnored private let sent = SavedValue<[String: Date]>("axr.journal.sent.v1")
    @ObservationIgnored private var sentAt: Date?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?

    init() { folderName = bookmark.load().flatMap(Self.resolve)?.lastPathComponent }

    /// Пока приложение живо, в том числе когда играет в фоне.
    func start() {
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15 * 60))
                self?.send()
            }
        }
    }

    func choose(_ folder: URL) {
        let isOpen = folder.startAccessingSecurityScopedResource()
        defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
        guard let data = try? folder.bookmarkData() else {
            isFailing = true
            return log.error("[journal] папка для копии не запомнилась")
        }
        bookmark.save(data)
        sent.save([:])
        (folderName, isFailing, sentAt) = (folder.lastPathComponent, false, nil)
        send(isUrgent: true)
    }

    /// Прежние копии в папке остаются: стереть их может «Очистить журнал».
    func turnOff() {
        bookmark.defaults.removeObject(forKey: bookmark.key)
        (folderName, isFailing) = (nil, false)
    }

    /// `isUrgent` — приложение уходит с экрана или пользователь отметил проблему.
    func send(isUrgent: Bool = false) {
        guard folderName != nil, work == nil, let data = bookmark.load() else { return }
        // На мобильной сети не чаще раза в час, даже если просят срочно.
        let gap: TimeInterval = NetworkPathObserver.shared.isMobile ? 3600 : isUrgent ? 60 : 15 * 60
        if let sentAt, Date().timeIntervalSince(sentAt) < gap { return }
        sentAt = Date()
        let model = UIDevice.current.model, known = sent.load() ?? [:]
        // Свёрнутому приложению нужно несколько секунд, чтобы дописать копию.
        let background = UIApplication.shared.beginBackgroundTask(withName: "AxrTube journal")
        work = Task {
            do {
                sent.save(try await Self.copy(to: data, model: model, sent: known))
                isFailing = false
            } catch {
                isFailing = true
                log.error("[journal] копия не записана: \((error as NSError).domain) \((error as NSError).code)")
            }
            UIApplication.shared.endBackgroundTask(background)
            work = nil
        }
    }

    /// Убирает копии вместе с журналом.
    func clear() async {
        await work?.value
        if let data = bookmark.load() { await Self.erase(in: data, model: UIDevice.current.model) }
        sent.save([:])
        sentAt = nil
    }

    // Папка может быть в iCloud: на главном потоке к ней не обращаемся.
    @concurrent private static func copy(to bookmark: Data, model: String, sent: [String: Date]) async throws -> [String: Date] {
        try open(bookmark, model: model) { try $0.update(Journal.shared.files(), sent: sent) }
    }

    @concurrent private static func erase(in bookmark: Data, model: String) async {
        try? open(bookmark, model: model) { $0.clear() }
    }

    private nonisolated static func resolve(_ bookmark: Data) -> URL? {
        var isStale = false
        return try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
    }

    private nonisolated static func open<Answer>(_ bookmark: Data, model: String, _ work: (JournalMirror) throws -> Answer) throws -> Answer {
        guard let source = Journal.shared.directory, let folder = resolve(bookmark) else { throw CocoaError(.fileNoSuchFile) }
        let isOpen = folder.startAccessingSecurityScopedResource()
        defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
        var refusal: NSError?, result: Result<Answer, Error>?
        NSFileCoordinator().coordinate(writingItemAt: folder, options: .forMerging, error: &refusal) { place in
            result = Result { try work(JournalMirror(from: source, to: place.appendingPathComponent(model, isDirectory: true))) }
        }
        guard let result else { throw refusal ?? CocoaError(.fileWriteUnknown) }
        return try result.get()
    }
}
#endif
