import SwiftUI
import UIKit
import AxrTubeCore

/// Окно «Поделиться». Пока не нажата кнопка, ничего не сохраняется и не отправляется.
final class ShareViewController: UIViewController {
    private lazy var model = ShareModel(context: extensionContext)

    override func viewDidLoad() {
        super.viewDidLoad()
        // Тему приложение кладёт в общую папку: своих настроек у расширения нет.
        let theme = UserDefaults(suiteName: ShareIntentInbox.appGroup)?.string(forKey: "axrtube_share_appearance")
        overrideUserInterfaceStyle = switch theme.flatMap(AppSettings.Appearance.init) {
        case .dark, .matrix: .dark
        case .light: .light
        case .system, nil: .unspecified
        }
        preferredContentSize = CGSize(width: view.bounds.width, height: 360)

        let panel = UIHostingController(rootView: SharePanel(model: model))
        addChild(panel)
        panel.view.frame = view.bounds
        panel.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(panel.view)
        panel.didMove(toParent: self)
    }
}

private struct SharePanel: View {
    let model: ShareModel
    private let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.31, green: 1, blue: 0.58, alpha: 1)
            : UIColor(red: 0.03, green: 0.43, blue: 0.23, alpha: 1)
    })

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                switch model.content {
                case .searching: ProgressView("Ищу видео…")
                case .nothing:
                    ContentUnavailableView("Здесь нет ролика YouTube", systemImage: "play.slash",
                                           description: Text("Поделитесь ссылкой на ролик или канал."))
                case .video(let id):
                    button("Открыть в AxrTube", "play.fill", .openVideo, id).buttonStyle(.borderedProminent)
                    button("Смотреть позже", "clock.badge.plus", .watchLater, id).buttonStyle(.bordered)
                    button("Добавить в очередь", "text.line.last.and.arrowtriangle.forward", .enqueueVideo, id).buttonStyle(.bordered)
                case .feed(let address):
                    button("Добавить канал в RSS-ленты", "dot.radiowaves.left.and.right", .subscribeRSS, address).buttonStyle(.bordered)
                }
                if let note = model.note {
                    Text(note).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .controlSize(.large)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("AxrTube")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Закрыть", systemImage: "xmark", action: model.close) } }
        }
        .tint(accent)
        .task { await model.search() }
    }

    private func button(_ title: String, _ icon: String, _ kind: ShareIntentInbox.Kind, _ value: String) -> some View {
        let isDone = model.done.contains(kind)
        return Button { model.send(kind, value) } label: {
            Label(isDone ? "Готово" : title, systemImage: isDone ? "checkmark" : icon).frame(maxWidth: .infinity)
        }
        .disabled(isDone)
        .accessibilityIdentifier("share.\(kind.rawValue)")
    }
}
