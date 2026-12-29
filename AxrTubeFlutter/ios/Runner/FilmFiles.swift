import Flutter
import UIKit
import UniformTypeIdentifiers

/// Файлы с фильмами и торрентами: выбранные в «Файлах» и присланные из других приложений. Сам файл остаётся на
/// своём месте: копия фильма заняла бы столько же, сколько он сам.
@MainActor
final class FilmFiles: NSObject, UIDocumentPickerDelegate {
    private static let shelf = "filmBookmarks", remembered = 30

    private var asked: FlutterResult?

    init(_ registrar: any FlutterPluginRegistrar) {
        super.init()
        FlutterMethodChannel(name: "axrtube/film", binaryMessenger: registrar.messenger()).setMethodCallHandler { [weak self] call, result in
            MainActor.assumeIsolated {
                guard call.method == "pick" else { return result(FlutterMethodNotImplemented) }
                self?.pick(result)
            }
        }
        reopen()
    }

    private func pick(_ result: @escaping FlutterResult) {
        asked?(nil)
        asked = nil
        guard let top = SystemSheets.top else { return result(nil) }
        asked = result
        // Своих имён для MKV и .torrent у iOS нет, поэтому показываем все файлы: лишнее приложение отклонит словами.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item])
        picker.delegate = self
        top.present(picker, animated: true)
    }

    func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let result = asked else { return }
        asked = nil
        guard let file = urls.first else { return result(nil) }
        Task {
            do {
                let size = try await Self.meet(file)
                result(["uri": file.absoluteString, "name": file.lastPathComponent, "size": size])
            } catch {
                result(FlutterError(code: "film", message: "Файл не открылся: \(error.localizedDescription)", details: nil))
            }
        }
    }

    func documentPickerWasCancelled(_: UIDocumentPickerViewController) {
        asked?(nil)
        asked = nil
    }

    /// Получает право читать файл сейчас и после перезапуска. Файл из iCloud сначала скачивает система.
    static func meet(_ file: URL) async throws -> Int {
        let isForeign = file.startAccessingSecurityScopedResource()
        let size = try await Task.detached {
            var problem: NSError?, size = 0
            NSFileCoordinator().coordinate(readingItemAt: file, options: .withoutChanges, error: &problem) { place in
                size = (try? place.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            }
            if let problem { throw problem }
            return size
        }.value
        if isForeign, let mark = try? file.bookmarkData() {
            var marks = UserDefaults.standard.array(forKey: shelf) as? [Data] ?? []
            marks.removeAll { resolve($0) == file }
            marks.append(mark)
            UserDefaults.standard.set(marks.suffix(remembered).map { $0 }, forKey: shelf)
        }
        return size
    }

    private static func resolve(_ mark: Data) -> URL? {
        var isStale = false
        return try? URL(resolvingBookmarkData: mark, options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &isStale)
    }

    /// Недосмотренный фильм должен открыться и завтра.
    private func reopen() {
        for mark in UserDefaults.standard.array(forKey: Self.shelf) as? [Data] ?? [] {
            _ = Self.resolve(mark)?.startAccessingSecurityScopedResource()
        }
    }
}

/// Ссылки и файлы, которые открыли в AxrTube из другого приложения. Экран может подписаться позже, чем они придут.
@MainActor
final class Gifts {
    static let shared = Gifts()

    private var news: NewsStream?
    private var isHeard = false
    private var waiting: [String] = []

    func connect(_ registrar: any FlutterPluginRegistrar) {
        let news = NewsStream("axrtube/links", registrar)
        news.onListen = { [weak self] in self?.heard() }
        news.onCancel = { [weak self] in self?.isHeard = false }
        self.news = news
    }

    private func heard() {
        isHeard = true
        // Подписка ещё не закончена: первую новость шлём следующим шагом.
        DispatchQueue.main.async { [self] in
            waiting.forEach { news?.say($0) }
            waiting = []
        }
    }

    /// Торрент открываем сразу. Остальные файлы присылают и ради отправки на другое устройство: что с ними делать, спросит экран.
    func take(_ links: [URL]) {
        let files = links.filter { $0.isFileURL && $0.pathExtension.lowercased() != "torrent" }
        links.filter { !files.contains($0) }.forEach(take)
        CourierBridge.offer(files)
    }

    private func take(_ link: URL) {
        guard link.isFileURL else { return tell(link.absoluteString) }
        Task {
            _ = try? await FilmFiles.meet(link)
            tell(link.path)
        }
    }

    private func tell(_ text: String) {
        if isHeard { news?.say(text) } else { waiting.append(text) }
    }
}
