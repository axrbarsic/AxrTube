import WebKit

/// Одно окно браузера: страница и просьбы экрана. Входы на сайты общие для всех окон, их хранит система.
@MainActor
public final class WebWindow: NSObject {
    public let page: WKWebView
    let gift: WebGift
    private let films: WebFilms
    let shield: ShieldPage
    let say: (String, Any?) -> Void
    private var sights: [NSKeyValueObservation] = []
    private var isGone = false

    /// Где остановились: страница и путь назад. Живёт, пока живо приложение.
    static var kept: Any?

    public init(url: String, style: String, resumes: Bool, watcher: String = "", guard: String = "",
                shield choice: [String: Any] = [:], say: @escaping (String, Any?) -> Void) {
        let paint = WebPaint(rawValue: style) ?? .site, about = WKWebViewConfiguration()
        self.say = say
        gift = WebGift(say)
        films = WebFilms(say)
        shield = ShieldPage(about.userContentController)
        films.settle(in: about.userContentController, watcher: watcher, wear: shield.wear)
        about.websiteDataStore = .default()
        about.preferences.javaScriptCanOpenWindowsAutomatically = false
        // Реклама со звуком не перебьёт ролик: играет только то, что нажали.
        about.mediaTypesRequiringUserActionForPlayback = .all
        paint.scripts.forEach(shield.wear)
        shield.settle(guard: `guard`)
        if !choice.isEmpty { WebShield.shared.settle(choice) }
        #if os(iOS)
        about.allowsInlineMediaPlayback = true
        // Движок тот же, что у Safari. Без этих слов многие сайты считают его чужим и показывают вид для компьютера или отказ.
        about.applicationNameForUserAgent = "Version/26.0 Mobile/15E148 Safari/604.1"
        #endif
        page = WKWebView(frame: .zero, configuration: about)
        super.init()
        page.navigationDelegate = self
        page.uiDelegate = self
        page.allowsBackForwardNavigationGestures = true
        #if os(iOS)
        page.overrideUserInterfaceStyle = paint.isDark ? .dark : .light
        // Отступы уже сделал экран.
        page.scrollView.contentInsetAdjustmentBehavior = .never
        page.scrollView.keyboardDismissMode = .interactive
        if paint.isDark {
            // Фон темы: его видно, пока страница грузится и когда её тянут за край.
            let night = paint == .matrix
                ? UIColor(red: 1 / 255, green: 5 / 255, blue: 4 / 255, alpha: 1) : UIColor(white: 0.06, alpha: 1)
            (page.isOpaque, page.backgroundColor, page.underPageBackgroundColor) = (false, night, night)
        }
        #endif
        watch()
        if resumes, let kept = Self.kept { page.interactionState = kept } else { go(url) }
    }

    public func go(_ address: String) {
        guard let url = URL(string: address) else { return say("trouble", "Такого адреса не бывает") }
        page.load(URLRequest(url: url))
    }

    /// `false` — такой просьбы браузер не знает.
    public func obey(_ wish: String, _ about: Any?) -> Bool {
        switch wish {
        case "go": go(about as? String ?? "")
        case "back": page.goBack()
        case "forward": page.goForward()
        case "reload": page.reload()
        case "stop": page.stopLoading()
        case "ask": tellFilms("tell")
        case "shield":
            WebShield.shared.settle(about as? [String: Any] ?? [:])
            page.reload()
        case "calm": calm()
        case "pass": page.evaluateJavaScript("postMessage(\(about as? String ?? "0"), '*'); 0")
        case "shrink": page.closeAllMediaPresentations()
        case "keep": keep()
        // Пока страницу не видно, она не играет.
        case "rest": page.setAllMediaPlaybackSuspended(about as? Bool ?? false)
        default: return false
        }
        return true
    }

    private func keep() { if !isGone { Self.kept = page.interactionState } }

    public func close() {
        keep()
        sights = []
        page.stopLoading()
        films.leave(page.configuration.userContentController)
        shield.leave()
        (page.navigationDelegate, page.uiDelegate) = (nil, nil)
    }

    /// Забыть входы на все сайты.
    public static func forget() async {
        kept = nil
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    private func watch() {
        sights = [
            page.observe(\.estimatedProgress) { [weak self] page, _ in
                MainActor.assumeIsolated { self?.say("progress", Int(page.estimatedProgress * 100)) }
            },
            page.observe(\.title) { [weak self] _, _ in MainActor.assumeIsolated { self?.tell() } },
            page.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.tell() } },
            page.observe(\.canGoBack) { [weak self] _, _ in MainActor.assumeIsolated { self?.tell() } },
            page.observe(\.canGoForward) { [weak self] _, _ in MainActor.assumeIsolated { self?.tell() } },
        ]
    }

    func tell() {
        guard let url = page.url else { return }
        say("page", ["url": url.absoluteString, "title": page.title ?? "", "back": page.canGoBack, "forward": page.canGoForward] as [String: Any])
    }

    func gone() {
        isGone = true
        say("gone", nil)
    }
}
