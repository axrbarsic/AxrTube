import UIKit

/// Системные окна «Поделиться» и «Сохранить в Файлы».
@MainActor
final class SystemSheets: NSObject, UIDocumentPickerDelegate {
    private var onSaved: ((Bool) -> Void)?

    static var top: UIViewController? {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    func share(_ things: [Any]) {
        guard !things.isEmpty, let top = Self.top else { return }
        let sheet = UIActivityViewController(activityItems: things, applicationActivities: nil)
        // На iPad окну нужно место, откуда оно выходит.
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 80, width: 1, height: 1)
        top.present(sheet, animated: true)
    }

    /// `false`, если человек передумал.
    func save(_ text: String, name: String, done: @escaping (Bool) -> Void) {
        let file = URL.temporaryDirectory.appending(path: name.replacingOccurrences(of: "/", with: "-"))
        guard let top = Self.top, (try? Data(text.utf8).write(to: file)) != nil else { return done(false) }
        onSaved?(false)
        onSaved = done
        let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
        picker.delegate = self
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(true) }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(false) }

    private func finish(_ isSaved: Bool) {
        onSaved?(isSaved)
        onSaved = nil
    }
}
