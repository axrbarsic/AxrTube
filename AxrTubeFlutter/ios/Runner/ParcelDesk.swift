import AudioToolbox
import Courier
import FilmStage
import Flutter
import PhotosUI
import QuickLook
import UIKit
import UniformTypeIdentifiers

/// Окна iPhone для передачи файлов: «Файлы», папки и «Фото». Принятое ложится в папку AxrTube в «Файлах».
@MainActor
final class ParcelDesk: NSObject, UIDocumentPickerDelegate, PHPickerViewControllerDelegate, QLPreviewControllerDataSource {
    private let work = LongWork(), guest = PhoneGuest()
    private var bridge: CourierBridge?
    private var picked: (([URL], Bool) -> Void)?

    init(_ registrar: any FlutterPluginRegistrar) {
        super.init()
        bridge = CourierBridge(
            registrar.messenger(), NewsStream("axrtube/parcels/news", registrar), name: UIDevice.current.model,
            home: .applicationSupportDirectory.appending(path: "courier"), target: .documentsDirectory,
            .init(pick: { [weak self] in self?.pick($0, $1) }, show: Self.show, open: { [weak self] in self?.open($0) }, work: { [weak self] in self?.keep($0) }, chime: Self.chime,
                  join: { [guest] in try await guest.join($0, $1, $2) })
        )
    }

    private func pick(_ what: String, _ done: @escaping ([URL], Bool) -> Void) {
        guard let top = SystemSheets.top else { return }
        picked = done
        if what == "photos" {
            var wish = PHPickerConfiguration()
            wish.selectionLimit = 0
            // Исходный файл, а не пересжатый.
            wish.preferredAssetRepresentationMode = .current
            let picker = PHPickerViewController(configuration: wish)
            picker.delegate = self
            return top.present(picker, animated: true)
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: what == "folder" ? [.folder] : [.item])
        picker.allowsMultipleSelection = true
        picker.delegate = self
        top.present(picker, animated: true)
    }

    func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { picked?(urls, false) }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard !results.isEmpty, let done = picked else { return }
        Task {
            var copies: [URL] = []
            for one in results { if let copy = await Self.copy(one.itemProvider) { copies.append(copy) } }
            done(copies, true)
        }
    }

    /// «Фото» отдаёт файл только на время ответа. Копия на том же диске места почти не занимает.
    private static func copy(_ photo: NSItemProvider) async -> URL? {
        guard let kind = photo.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .audiovisualContent) == true || UTType($0)?.conforms(to: .image) == true })
            ?? photo.registeredTypeIdentifiers.first else { return nil }
        return await withCheckedContinuation { answer in
            _ = photo.loadFileRepresentation(forTypeIdentifier: kind) { file, _ in
                guard let file else { return answer.resume(returning: nil) }
                // Не во временной папке: отправка может продолжиться и завтра.
                let place = URL.applicationSupportDirectory.appending(path: "courier/copies/\(UUID().uuidString)")
                try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                let copy = place.appending(path: file.lastPathComponent)
                answer.resume(returning: (try? FileManager.default.copyItem(at: file, to: copy)) == nil ? nil : copy)
            }
        }
    }

    private var seen: URL?

    /// Быстрый просмотр: там же «Поделиться» и «Сохранить в „Фото“».
    private func open(_ file: URL) {
        seen = file
        let preview = QLPreviewController()
        preview.dataSource = self
        SystemSheets.top?.present(preview, animated: true)
    }

    func numberOfPreviewItems(in _: QLPreviewController) -> Int { seen == nil ? 0 : 1 }

    func previewController(_: QLPreviewController, previewItemAt _: Int) -> any QLPreviewItem { seen! as NSURL }

    /// Одно открываем в «Файлах» на его месте.
    private static func show(_ places: [URL]) {
        guard let first = places.first else { return }
        let folder = (try? first.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true ? first : first.deletingLastPathComponent()
        guard var link = URLComponents(url: folder, resolvingAgainstBaseURL: false) else { return }
        link.scheme = "shareddocuments"
        if let url = link.url { UIApplication.shared.open(url) }
    }

    /// С выключенным звуком телефон только дрогнет.
    private static func chime(_ file: URL) {
        var sound: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(file as CFURL, &sound) == noErr else { return }
        AudioServicesPlayAlertSoundWithCompletion(sound) { AudioServicesDisposeSystemSoundID(sound) }
    }

    /// Экран горит, а свёрнутому приложению iOS разрешает закончить начатое.
    private func keep(_ parcel: Parcel?) {
        ScreenHold.set("parcel", parcel != nil)
        guard let parcel else { return work.finish() }
        work.keep(parcel.isMine ? "Отправляю" : "Принимаю", parcel.title, parcel.size == 0 ? 0 : Double(parcel.done) / Double(parcel.size))
    }
}
