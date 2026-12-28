import WebKit

/// Сайты в цветах приложения. Тёмный вид сайт может дать сам; если не дал, светлое становится тёмным,
/// а картинки и видео остаются собой. В «Матрице» поверх этого всё зеленеет.
enum WebPaint: String {
    case site, dark, matrix

    var isDark: Bool { self != .site }

    var scripts: [WKUserScript] {
        guard isDark else { return [] }
        let green = self == .matrix ? "grayscale(1) sepia(1) hue-rotate(65deg) saturate(2.4) brightness(.92)" : ""
        return [
            script(Self.start.replacingOccurrences(of: "GREEN", with: green), .atDocumentStart),
            script(Self.look, .atDocumentEnd),
        ]
    }

    /// Свой мир: страница этих слов не видит и не мешает им.
    private func script(_ text: String, _ time: WKUserScriptInjectionTime) -> WKUserScript {
        WKUserScript(source: text, injectionTime: time, forMainFrameOnly: true, in: .defaultClient)
    }

    private static let start = """
    window.axrPaint = (() => {
      const sheet = document.createElement('style');
      const green = 'GREEN';
      const paint = (turned) => {
        const all = [turned ? 'invert(1) hue-rotate(180deg)' : '', green].join(' ').trim();
        sheet.textContent = (all ? `html{filter:${all} !important}` : '') + (turned
          ? `html{background:#fff !important} img,video,canvas,iframe,embed,object,[style*="background-image"]{filter:invert(1) hue-rotate(180deg)}`
          : '');
        if (!sheet.isConnected) (document.head || document.documentElement).append(sheet);
      };
      paint(false);
      return paint;
    })();
    """

    /// Тёмные буквы бывают только на светлом. Часть сайтов красит себя уже после загрузки, поэтому смотрим дважды.
    private static let look = """
    (() => {
      const isLight = () => {
        const [r, g, b] = getComputedStyle(document.body).color.match(/[\\d.]+/g).map(Number);
        return 0.3 * r + 0.59 * g + 0.11 * b < 128;
      };
      const check = () => document.body && window.axrPaint(isLight());
      check();
      addEventListener('load', () => setTimeout(check, 300));
    })();
    """
}
