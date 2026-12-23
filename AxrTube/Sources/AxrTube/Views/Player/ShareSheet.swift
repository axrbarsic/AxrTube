#if os(iOS)
import UIKit

/// Системное окно «Поделиться» поверх всего, что сейчас открыто.
@MainActor
enum ShareSheet {
    static func present(_ link: URL, onClose: @escaping () -> Void) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.first(where: { $0.activationState == .foregroundActive })?.keyWindow?.rootViewController
        else { return onClose() }
        while let next = top.presentedViewController { top = next }

        let sheet = UIActivityViewController(activityItems: [link], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, _, _, _ in onClose() }
        // На iPad окно обязано знать, откуда оно появилось, иначе UIKit завершит приложение.
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        top.present(sheet, animated: true)
    }
}
#endif
