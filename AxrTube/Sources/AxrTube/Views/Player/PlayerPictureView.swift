#if os(iOS)
import AVFoundation
import UIKit

/// Картинка плеера: одна на всё приложение. Она переезжает между страницей ролика,
/// мини-плеером и лентой, поэтому видео при этом не прерывается.
final class PlayerPictureView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }

    /// `layerClass` гарантирует тип слоя.
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    init(player: AVPlayer) {
        super.init(frame: .zero)
        backgroundColor = .black
        playerLayer.player = player
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
#endif
