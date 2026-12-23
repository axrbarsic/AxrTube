#if os(iOS)
import SwiftUI
import UIKit
import AxrTubeCore

/// Страница ролика поверх приложения. Показывает её UIKit, а не `fullScreenCover`:
/// только так она поворачивается, когда остальные экраны стоят вертикально.
struct PlayerCover: UIViewRepresentable {
    @Environment(PlayerStateStore.self) private var player
    @Environment(SettingsStore.self) private var settings
    @Environment(AuthService.self) private var account
    @Environment(PlayerRouter.self) private var router

    func makeCoordinator() -> PlayerCoverPresenter { PlayerCoverPresenter(player: player) }

    func makeUIView(context: Context) -> UIView {
        let anchor = PlayerCoverAnchor()
        anchor.isUserInteractionEnabled = false
        anchor.onAppear = { [weak presenter = context.coordinator] in presenter?.update() }
        context.coordinator.anchor = anchor
        return anchor
    }

    func updateUIView(_ view: UIView, context: Context) {
        let presenter = context.coordinator
        presenter.style = switch settings.settings.appearance {
        case .system: .unspecified
        case .dark, .matrix: .dark
        case .light: .light
        }
        // Экран UIKit начинает окружение SwiftUI с нуля.
        presenter.page = { [player, settings, account, router] visit, video in
            AnyView(PlayerCoverPage(video: video, visit: visit)
                .environment(player).environment(settings).environment(account).environment(router))
        }
        // Чтение здесь и вызывает обновление, когда страницу просят открыть или закрыть.
        if player.fullScreenRequestID != nil || presenter.isShowing { presenter.update() }
    }
}

private struct PlayerCoverPage: View {
    let video: Video
    let visit: UUID
    @Environment(SettingsStore.self) private var settings
    @State private var phase = ScenePhase.active

    var body: some View {
        PlayerView(video: video, requestID: visit)
            .preferredColorScheme(settings.settings.appearance.colorScheme)
            // Вне сцены SwiftUI всегда считает приложение свёрнутым.
            .environment(\.scenePhase, phase)
            .onReceive(event(UIApplication.didBecomeActiveNotification)) { _ in phase = .active }
            .onReceive(event(UIApplication.willResignActiveNotification)) { _ in phase = .inactive }
            .onReceive(event(UIApplication.didEnterBackgroundNotification)) { _ in phase = .background }
            .onReceive(event(UIApplication.willEnterForegroundNotification)) { _ in phase = .inactive }
    }

    private func event(_ name: Notification.Name) -> NotificationCenter.Publisher {
        NotificationCenter.default.publisher(for: name)
    }
}

/// Место в окне, над которым открывается страница.
private final class PlayerCoverAnchor: UIView {
    var onAppear: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onAppear?() }
    }
}

/// Экран страницы: разрешает поворот и сообщает, если его закрыла система.
private final class PlayerCoverController: UIHostingController<AnyView> {
    var onClosed: (() -> Void)?

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        ScreenRotation.shared.isLandscape ? .allButUpsideDown : .portrait
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { onClosed?() }
    }
}

/// Приводит экран к тому, чего хочет `PlayerStateStore`: показывает, убирает или меняет страницу.
@MainActor
final class PlayerCoverPresenter {
    weak var anchor: UIView?
    var page: ((UUID, Video) -> AnyView)?
    var style = UIUserInterfaceStyle.unspecified {
        didSet { shown?.screen.overrideUserInterfaceStyle = style }
    }

    private weak var player: PlayerStateStore?
    private var shown: (screen: PlayerCoverController, visit: UUID)?
    private var isOpening = false
    private var isClosing = false
    private var mustClose = false
    private var isUpdateQueued = false
    private var isWaitingForOthers = false

    init(player: PlayerStateStore) { self.player = player }

    var isShowing: Bool { shown != nil }

    /// В следующем проходе: внутри своей раскладки SwiftUI не даёт ни показать экран, ни убрать.
    func update() {
        guard !isUpdateQueued else { return }
        isUpdateQueued = true
        Task { [weak self] in
            self?.isUpdateQueued = false
            self?.follow()
        }
    }

    private func follow() {
        guard !isOpening, !isClosing, let player else { return }
        if let shown {
            if shown.screen.isBeingDismissed { return }
            if shown.screen.presentingViewController == nil {
                closed(shown.screen, byItself: true)
            } else if mustClose || shown.visit != player.fullScreenRequestID {
                // Посещение не меняется, пока очередь идёт дальше, поэтому страница между роликами не мигает.
                isClosing = true
                shown.screen.dismiss(animated: false) { [weak self, screen = shown.screen] in self?.closed(screen, byItself: false) }
            }
        } else if let visit = player.fullScreenRequestID, let video = player.currentVideo {
            open(visit, video, player)
        }
    }

    private func open(_ visit: UUID, _ video: Video, _ player: PlayerStateStore) {
        guard let page, var top = anchor?.window?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        for busy in [top.presentedViewController, top].compactMap(\.self) where busy.isBeingPresented || busy.isBeingDismissed {
            return wait(for: busy)
        }
        guard top.viewIfLoaded?.window != nil else { return }

        let screen = PlayerCoverController(rootView: page(visit, video))
        screen.modalPresentationStyle = .fullScreen
        screen.overrideUserInterfaceStyle = style
        screen.view.backgroundColor = .black
        screen.onClosed = { [weak self, weak screen] in
            // Когда закрываем сами, об этом сообщит завершение `dismiss`.
            if let self, let screen, !self.isClosing { self.closed(screen, byItself: true) }
        }
        shown = (screen, visit)
        isOpening = true
        // Под открытой страницей SwiftUI не обновляется, поэтому закрывает её прямой вызов.
        player.dismissPlayerAction = { [weak self, weak screen] in
            guard let self, let screen, self.shown?.screen === screen else { return }
            self.mustClose = true
            self.update()
        }
        top.present(screen, animated: false) { [weak self, weak screen] in
            guard let self, let screen, self.shown?.screen === screen else { return }
            self.isOpening = false
            self.update()
        }
    }

    /// Открыть страницу поверх экрана, который ещё движется, UIKit не даст.
    private func wait(for other: UIViewController) {
        guard !isWaitingForOthers, let movement = other.transitionCoordinator else { return }
        isWaitingForOthers = movement.animate(alongsideTransition: nil) { [weak self] _ in
            self?.isWaitingForOthers = false
            self?.update()
        }
    }

    private func closed(_ screen: PlayerCoverController, byItself: Bool) {
        guard let shown, shown.screen === screen else { return }
        let wasAsked = mustClose
        self.shown = nil
        (isOpening, isClosing, mustClose) = (false, false, false)
        player?.dismissPlayerAction = nil
        if byItself, !wasAsked, player?.fullScreenRequestID == shown.visit { player?.minimize() }
        update()
    }
}
#endif
