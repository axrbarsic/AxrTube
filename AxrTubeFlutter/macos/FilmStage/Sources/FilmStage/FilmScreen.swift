import AppKit

/// Окно, в котором рисует движок. Мышь над ним достаётся кнопкам Flutter.
final class FilmCanvas: NSView {
    override func hitTest(_: NSPoint) -> NSView? { nil }
}

/// Место фильма на экране Flutter. Мест бывает несколько: страница и свёрнутый ролик под ней.
/// Картинка одна и живёт в самом большом.
public final class FilmPlace: NSView {
    private let screen: FilmScreen

    public init(_ player: FilmPlayer) {
        screen = player.screen
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = .black
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { nil }

    override public func hitTest(_: NSPoint) -> NSView? { nil }
    override public func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        screen.update(self)
    }

    override public func layout() {
        super.layout()
        screen.update(self)
    }
}

@MainActor
final class FilmScreen {
    let canvas = FilmCanvas()
    private let places = NSHashTable<NSView>.weakObjects()

    init() { canvas.autoresizingMask = [.width, .height] }

    var isShown: Bool { canvas.window != nil && canvas.bounds.width > 1 }

    func update(_ place: NSView) {
        if place.window == nil { places.remove(place) } else { places.add(place) }
        let seen = places.allObjects.filter { $0.window != nil }
        guard let best = seen.max(by: { area($0) < area($1) }) else { return }
        if canvas.superview !== best { best.addSubview(canvas) }
        canvas.frame = best.bounds
    }

    private func area(_ place: NSView) -> CGFloat { place.bounds.width * place.bounds.height }
}
