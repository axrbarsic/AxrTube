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

#if os(macOS)
import AppKit
import AVFoundation

/// Картинка плеера: одна на всё приложение, переезжает туда, где её видно.
final class PlayerPictureView: NSView {
    let playerLayer = AVPlayerLayer()

    init(player: AVPlayer) {
        super.init(frame: .zero)
        playerLayer.player = player
        playerLayer.backgroundColor = .black
        layer = playerLayer
        wantsLayer = true
    }

    /// Мышь над видео достаётся кнопкам, которые рисует Flutter.
    override func hitTest(_: NSPoint) -> NSView? { nil }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
#endif
