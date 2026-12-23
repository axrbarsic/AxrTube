import Foundation

extension TranscriptBookPolicy {
    public static func markdownEscaped(_ value: String) -> String {
        var result = value.replacingOccurrences(of: "\\", with: "\\\\")
        for character in ["`", "*", "_", "[", "]", "<", ">", "#", "|"] {
            result = result.replacingOccurrences(of: character, with: "\\\(character)")
        }
        return result
    }

    public static func markdown(for document: TranscriptBookDocument) -> String {
        let title = markdownEscaped(document.metadata.title.isEmpty ? "Стенограмма" : document.metadata.title)
        let author = markdownEscaped(document.metadata.channelTitle.isEmpty ? "Неизвестный канал" : document.metadata.channelTitle)
        let date = ISO8601DateFormatter().string(from: document.generatedAt)
        var lines = [
            "# \(title)",
            "",
            "> \(author)",
            "",
            "- [Исходное видео](\(document.metadata.videoURL.absoluteString))",
            "- Язык: \(document.languageDisplayName)",
            "- Длительность: \(TranscriptExportPolicy.timestamp(document.duration))",
            "- Создано: \(date)",
            "",
            "## Оглавление",
            "",
        ]
        for section in document.sections {
            let timestamp = TranscriptExportPolicy.timestamp(section.startTime)
            lines.append("- [Раздел \(section.index + 1), \(timestamp)](#\(section.id))")
        }
        lines.append(contentsOf: ["", "---", ""])
        for section in document.sections {
            let timestamp = TranscriptExportPolicy.timestamp(section.startTime)
            lines.append("<a id=\"\(section.id)\"></a>")
            lines.append("## Раздел \(section.index + 1) · \(timestamp)")
            lines.append("")
            for paragraph in section.paragraphs {
                let seconds = max(0, Int(paragraph.startTime.rounded(.down)))
                let marker = TranscriptExportPolicy.timestamp(paragraph.startTime)
                lines.append("### [\(marker)](\(document.metadata.videoURL.absoluteString)&t=\(seconds)s)")
                lines.append("")
                lines.append(markdownEscaped(paragraph.text))
                lines.append("")
            }
        }
        lines.append(contentsOf: [
            "---",
            "",
            "[Открыть исходный ролик](\(document.metadata.videoURL.absoluteString))",
            "",
        ])
        return lines.joined(separator: "\n")
    }

    public static func htmlEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    public static func html(for document: TranscriptBookDocument) -> String {
        let title = htmlEscaped(document.metadata.title.isEmpty ? "Стенограмма" : document.metadata.title)
        let author = htmlEscaped(document.metadata.channelTitle.isEmpty ? "Неизвестный канал" : document.metadata.channelTitle)
        let sourceURL = htmlEscaped(document.metadata.videoURL.absoluteString)
        let language = htmlEscaped(document.languageDisplayName)
        let languageCode = htmlEscaped(baseLanguage(document.languageCode))
        let created = htmlEscaped(ISO8601DateFormatter().string(from: document.generatedAt))
        let duration = htmlEscaped(TranscriptExportPolicy.timestamp(document.duration))
        let tableOfContents = document.sections.map { section in
            let timestamp = htmlEscaped(TranscriptExportPolicy.timestamp(section.startTime))
            return "<a href=\"#\(section.id)\"><span>Раздел \(section.index + 1)</span><time>\(timestamp)</time></a>"
        }.joined(separator: "\n")
        let chapters = document.sections.map { section in
            let timestamp = htmlEscaped(TranscriptExportPolicy.timestamp(section.startTime))
            let paragraphs = section.paragraphs.map { paragraph in
                let marker = htmlEscaped(TranscriptExportPolicy.timestamp(paragraph.startTime))
                let seconds = max(0, Int(paragraph.startTime.rounded(.down)))
                let text = htmlEscaped(paragraph.text)
                return """
                <article class="paragraph">
                  <a class="timestamp" href="\(sourceURL)&amp;t=\(seconds)s" aria-label="Открыть видео с отметки \(marker)">\(marker)</a>
                  <p>\(text)</p>
                </article>
                """
            }.joined(separator: "\n")
            return """
            <section class="chapter surface" id="\(section.id)">
              <header class="chapter-title">
                <span class="chapter-number">\(section.index + 1)</span>
                <div><p>Раздел \(section.index + 1)</p><time>\(timestamp)</time></div>
              </header>
              \(paragraphs)
            </section>
            """
        }.joined(separator: "\n")

        return """
        <!doctype html>
        <html lang="\(languageCode)">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
          <meta name="color-scheme" content="light dark">
          <title>\(title)</title>
          <style>
            :root {
              color-scheme: light dark;
              --accent: #ff3b30;
              --accent-soft: rgba(255, 59, 48, .12);
              --page: #f2f2f7;
              --surface: rgba(255, 255, 255, .72);
              --surface-solid: #ffffff;
              --text: #1c1c1e;
              --secondary: #636366;
              --hairline: rgba(60, 60, 67, .16);
              --shadow: 0 18px 60px rgba(36, 36, 40, .12);
              --radius: 30px;
              font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", sans-serif;
              font-synthesis: none;
            }
            @media (prefers-color-scheme: dark) {
              :root {
                --page: #000000;
                --surface: rgba(36, 36, 40, .74);
                --surface-solid: #1c1c1e;
                --text: #f5f5f7;
                --secondary: #aeaeb2;
                --hairline: rgba(235, 235, 245, .18);
                --shadow: 0 22px 70px rgba(0, 0, 0, .42);
              }
            }
            * { box-sizing: border-box; }
            html { scroll-behavior: smooth; background: var(--page); }
            body {
              margin: 0;
              min-height: 100vh;
              background:
                radial-gradient(circle at 12% 0%, rgba(255, 59, 48, .15), transparent 32rem),
                radial-gradient(circle at 92% 8%, rgba(10, 132, 255, .10), transparent 30rem),
                var(--page);
              color: var(--text);
              font-size: clamp(17px, 1.1vw, 19px);
              line-height: 1.64;
              -webkit-font-smoothing: antialiased;
            }
            a { color: inherit; }
            .topbar {
              position: sticky;
              z-index: 10;
              top: 0;
              display: flex;
              align-items: center;
              justify-content: space-between;
              min-height: 58px;
              padding: calc(8px + env(safe-area-inset-top)) max(20px, env(safe-area-inset-right)) 8px max(20px, env(safe-area-inset-left));
              border-bottom: 1px solid var(--hairline);
              background: color-mix(in srgb, var(--page) 72%, transparent);
              -webkit-backdrop-filter: blur(30px) saturate(170%);
              backdrop-filter: blur(30px) saturate(170%);
            }
            .brand { display: flex; align-items: center; gap: 10px; font-weight: 750; letter-spacing: -.02em; }
            .brand-mark { width: 14px; height: 22px; border-radius: 4px; background: var(--accent); box-shadow: 0 5px 18px rgba(255, 59, 48, .35); }
            .language { color: var(--secondary); font-size: .82rem; font-weight: 650; }
            main { width: min(920px, 100%); margin: 0 auto; padding: 42px max(18px, env(safe-area-inset-right)) 84px max(18px, env(safe-area-inset-left)); }
            .surface {
              background: var(--surface);
              border: 1px solid var(--hairline);
              border-radius: var(--radius);
              box-shadow: var(--shadow);
              -webkit-backdrop-filter: blur(34px) saturate(160%);
              backdrop-filter: blur(34px) saturate(160%);
            }
            .hero { padding: clamp(28px, 6vw, 64px); overflow: hidden; position: relative; }
            .hero::after { content: ""; position: absolute; width: 240px; height: 240px; border-radius: 50%; right: -100px; top: -120px; background: var(--accent-soft); }
            .eyebrow { margin: 0 0 18px; color: var(--accent); font-size: .76rem; font-weight: 800; letter-spacing: .12em; text-transform: uppercase; }
            h1 { max-width: 760px; margin: 0; font-size: clamp(2.25rem, 7vw, 4.8rem); line-height: 1.02; letter-spacing: -.055em; text-wrap: balance; }
            .author { margin: 22px 0 0; color: var(--secondary); font-size: 1.08rem; font-weight: 620; }
            .metadata { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 28px; }
            .metadata span { padding: 7px 12px; border-radius: 999px; background: var(--accent-soft); color: var(--text); font-size: .78rem; font-weight: 700; }
            .source { display: inline-flex; align-items: center; gap: 8px; margin-top: 28px; color: var(--accent); font-weight: 700; text-decoration: none; }
            .source:hover { text-decoration: underline; }
            .toc { margin-top: 22px; padding: 14px; display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 8px; }
            .toc a { display: flex; justify-content: space-between; gap: 20px; padding: 13px 15px; border-radius: 18px; text-decoration: none; background: color-mix(in srgb, var(--surface-solid) 70%, transparent); }
            .toc a:hover { background: var(--accent-soft); }
            .toc span { font-weight: 700; }
            .toc time { color: var(--secondary); font-variant-numeric: tabular-nums; }
            .chapter { margin-top: 22px; padding: clamp(24px, 5vw, 50px); }
            .chapter-title { display: flex; align-items: center; gap: 15px; margin-bottom: 30px; padding-bottom: 24px; border-bottom: 1px solid var(--hairline); }
            .chapter-number { display: grid; place-items: center; flex: 0 0 48px; width: 48px; height: 48px; border-radius: 16px; background: var(--accent); color: white; font-size: 1.15rem; font-weight: 800; box-shadow: 0 10px 28px rgba(255, 59, 48, .28); }
            .chapter-title p { margin: 0; font-size: 1.35rem; font-weight: 780; letter-spacing: -.025em; }
            .chapter-title time { display: block; color: var(--secondary); font-size: .82rem; font-variant-numeric: tabular-nums; }
            .paragraph { display: grid; grid-template-columns: 64px minmax(0, 1fr); gap: 18px; align-items: start; margin: 0 0 28px; scroll-margin-top: 82px; }
            .paragraph:last-child { margin-bottom: 0; }
            .paragraph p { margin: 0; text-wrap: pretty; overflow-wrap: anywhere; }
            .timestamp { position: sticky; top: 76px; display: inline-flex; justify-content: center; padding: 5px 8px; border-radius: 999px; background: var(--accent-soft); color: var(--accent); font-size: .72rem; font-weight: 800; font-variant-numeric: tabular-nums; text-decoration: none; }
            footer { padding: 28px max(20px, env(safe-area-inset-right)) calc(28px + env(safe-area-inset-bottom)) max(20px, env(safe-area-inset-left)); text-align: center; color: var(--secondary); font-size: .78rem; }
            @media (max-width: 620px) {
              main { padding-top: 20px; }
              .surface { --radius: 24px; }
              .hero { padding: 30px 24px; }
              .chapter { padding: 28px 22px; }
              .paragraph { grid-template-columns: 1fr; gap: 9px; margin-bottom: 30px; }
              .timestamp { position: static; width: fit-content; }
              .toc { grid-template-columns: 1fr; }
            }
            @media (prefers-reduced-transparency: reduce) {
              .topbar, .surface { background: var(--surface-solid); -webkit-backdrop-filter: none; backdrop-filter: none; }
            }
            @media (prefers-contrast: more) {
              :root { --hairline: currentColor; }
              .surface { border-width: 2px; box-shadow: none; }
            }
            @media print {
              .topbar { position: static; background: white; }
              body { background: white; color: black; font-size: 11pt; }
              main { width: 100%; padding: 0; }
              .surface { background: white; border: 1px solid #d1d1d6; box-shadow: none; break-inside: avoid; }
              .hero, .chapter { margin-top: 18pt; }
              .timestamp { position: static; }
            }
          </style>
        </head>
        <body>
          <header class="topbar">
            <div class="brand"><span class="brand-mark" aria-hidden="true"></span>AxrTube</div>
            <div class="language">\(language)</div>
          </header>
          <main>
            <section class="hero surface">
              <p class="eyebrow">Книга стенограммы</p>
              <h1>\(title)</h1>
              <p class="author">\(author)</p>
              <div class="metadata"><span>\(language)</span><span>\(duration)</span><span>\(created)</span></div>
              <a class="source" href="\(sourceURL)">Открыть исходное видео</a>
            </section>
            <nav class="toc surface" aria-label="Оглавление">\(tableOfContents)</nav>
            \(chapters)
          </main>
          <footer>Создано локально в AxrTube · <a href="\(sourceURL)">Исходное видео</a></footer>
        </body>
        </html>
        """
    }
}
