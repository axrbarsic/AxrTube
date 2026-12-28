#if os(iOS) || os(macOS)
import AVKit
import AxrTubeCore

private let log = AppLog(category: "Player")

/// Единственный слой видео. Мест на экране бывает несколько, но два слоя на одном плеере спорят,
/// и картинка остаётся только в одном из них. Поэтому слой один и переезжает туда, где его видно.
@MainActor
final class EmbeddedScreen {
    private let picture: PlayerPictureView
    private let floating = PictureInPicture()
    private let places = NSHashTable<SystemView>.weakObjects()
    private weak var last: SystemView?
    private var check: Task<Void, Never>?

    /// Уходить ли в окошко, когда приложение сворачивают.
    var allowsFloating = false {
        didSet { floating.startsAutomatically = allowsFloating }
    }

    init(player: AVPlayer) {
        picture = PlayerPictureView(player: player)
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        #if os(iOS)
        picture.isUserInteractionEnabled = false
        #endif
        floating.startsAutomatically = false
    }

    private static var isInFront: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState == .active
        #else
        NSApp.isActive
        #endif
    }

    /// Место появилось, исчезло или сменило размер.
    func update(_ place: SystemView, isNew: Bool = false) {
        if place.window == nil { places.remove(place) } else { places.add(place) }
        if isNew { last = place }
        settle()
    }

    /// Самое большое место и есть главное: страница ролика важнее мини-плеера под ней.
    private func settle() {
        let seen = places.allObjects.filter { $0.window != nil }
        guard let best = seen.max(by: { rank($0) < rank($1) }), picture.superview !== best else { return }
        picture.frame = best.bounds
        best.addSubview(picture)
        floating.attach(to: picture.playerLayer) {}
    }

    private func rank(_ place: SystemView) -> (CGFloat, Int) {
        (place.bounds.width * place.bounds.height, place === last ? 1 : 0)
    }

    /// Кнопка в плеере. `false`, если окошко сейчас невозможно.
    func float() -> Bool {
        guard floating.isAvailable else { return false }
        floating.toggle()
        return true
    }

    /// Дошёл ли кадр до экрана. `nil`, если места под видео сейчас нет или картинка ушла в окошко.
    var isShown: Bool? {
        guard !floating.isActive, places.allObjects.contains(where: { $0.window != nil }) else { return nil }
        return picture.window != nil && picture.playerLayer.isReadyForDisplay && picture.bounds.width > 1 && picture.bounds.height > 1
    }

    /// Через несколько секунд после начала пишет в журнал, дошла ли картинка до экрана.
    func watch(_ id: String) {
        check?.cancel()
        check = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, Self.isInFront else { return }
            let layer = picture.playerLayer, size = layer.player?.currentItem?.presentationSize ?? .zero
            let state = "видео \(Int(size.width))×\(Int(size.height)), место \(Int(picture.bounds.width))×\(Int(picture.bounds.height)), мест \(places.allObjects.count)"
            if layer.isReadyForDisplay, picture.window != nil {
                log.notice("[picture] \(id): показано, \(state)")
            } else {
                log.error("[picture] \(id): картинки нет, \(state), готово \(layer.isReadyForDisplay), на экране \(picture.window != nil)")
            }
        }
    }
}
#endif
