#if os(macOS)
import AppKit

public typealias FilmView = NSView
#else
import UIKit

public typealias FilmView = UIView
#endif

/// Окно, в котором рисует движок. Мышь и пальцы над ним достаются кнопкам Flutter.
final class FilmCanvas: FilmView {
    #if os(macOS)
    override func hitTest(_: NSPoint) -> NSView? { nil }
    #else
    override func hitTest(_: CGPoint, with _: UIEvent?) -> UIView? { nil }
    #endif
}

/// Место фильма на экране Flutter. Мест бывает несколько: страница и свёрнутый ролик под ней.
/// Картинка одна и живёт в самом большом.
public final class FilmPlace: FilmView {
    private let screen: FilmScreen

    public init(_ player: FilmPlayer) {
        screen = player.screen
        super.init(frame: .zero)
        #if os(macOS)
        wantsLayer = true
        layer?.backgroundColor = .black
        #else
        backgroundColor = .black
        isUserInteractionEnabled = false
        #endif
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { nil }

    #if os(macOS)
    override public func hitTest(_: NSPoint) -> NSView? { nil }
    override public func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        screen.update(self)
    }

    override public func layout() {
        super.layout()
        screen.update(self)
    }
    #else
    override public func didMoveToWindow() {
        super.didMoveToWindow()
        screen.update(self)
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        screen.update(self)
    }
    #endif
}

@MainActor
final class FilmScreen {
    let canvas = FilmCanvas()
    private let places = NSHashTable<FilmView>.weakObjects()

    init() {
        #if os(macOS)
        canvas.autoresizingMask = [.width, .height]
        #else
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        #endif
    }

    var isShown: Bool { canvas.window != nil && canvas.bounds.width > 1 }

    func update(_ place: FilmView) {
        if place.window == nil { places.remove(place) } else { places.add(place) }
        let seen = places.allObjects.filter { $0.window != nil }
        guard let best = seen.max(by: { area($0) < area($1) }) else { return }
        if canvas.superview !== best { best.addSubview(canvas) }
        canvas.frame = best.bounds
    }

    private func area(_ place: FilmView) -> CGFloat { place.bounds.width * place.bounds.height }
}
