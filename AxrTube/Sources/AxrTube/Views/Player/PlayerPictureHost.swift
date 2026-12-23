#if os(iOS)
import AVFoundation
import SwiftUI

/// Место, куда переезжает общая картинка плеера, когда `isOwner` становится истиной.
struct PlayerPictureHost: UIViewRepresentable {
    let picture: PlayerPictureView
    var fills = false
    let isOwner: Bool

    func makeUIView(context: Context) -> UIView {
        let place = UIView()
        place.backgroundColor = .black
        place.accessibilityElementsHidden = true
        return place
    }

    func updateUIView(_ place: UIView, context: Context) {
        let isHere = picture.superview === place
        guard isOwner else {
            if isHere { picture.removeFromSuperview() }
            return
        }
        picture.playerLayer.videoGravity = fills ? .resizeAspectFill : .resizeAspect
        guard !isHere else { return }
        picture.frame = place.bounds
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        place.addSubview(picture)
    }
}
#endif
