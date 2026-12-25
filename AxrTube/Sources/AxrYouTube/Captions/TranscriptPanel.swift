import AxrNetwork
import Foundation

/// Стенограмма из той же панели, что открывает сайт YouTube кнопкой «Показать текст видео».
/// Прямые адреса субтитров (`timedtext`) YouTube с конца 2026 года закрывает целым домашним сетям,
/// отвечая 429 даже на первый запрос дня, а панель отвечает и без входа, и без подтверждающих кодов.
package enum TranscriptPanel {
    private static let name = "PAmodern_transcript_view"
    /// Длинные ролики могут прийти частями; больше этого не бывает даже у стримов.
    private static let longest = 40
    /// Без этого списка ответ втрое тяжелее.
    private static let fields = "content(engagementPanelSectionListRenderer(content(sectionListRenderer(contents("
        + "itemSectionRenderer(contents(macroMarkersPanelItemViewModel("
        + "item(timelineItemViewModel(contentItems(transcriptSegmentViewModel(simpleText,timestamp)))),"
        + "onTap(innertubeCommand(watchEndpoint(startTimeSeconds)))))),continuationItemRenderer)))))"

    /// Пустой список, если у панели нет текста. `language` решает, какую из дорожек ролика пришлют.
    static func load(_ video: String, language: String, session: TrafficSession, gate: CaptionGate) async throws -> [CaptionCue] {
        var segments: [Segment] = [], body: [String: Any]? = ["panelId": name, "params": params(video)], seen: Set<String> = []
        for _ in 0..<longest {
            guard let ask = body else { break }
            let data = try await gate.data(for: request(ask, language: language), session: session)
            let answer = JSON(try JSONSerialization.jsonObject(with: data)), found = read(answer)
            segments += found
            let next = answer.first("continuationItemRenderer")?["continuationEndpoint", "continuationCommand", "token"].string
            body = next.flatMap { !found.isEmpty && seen.insert($0).inserted ? ["continuation": $0] : nil }
        }
        return cues(segments)
    }

    // MARK: Запрос

    private static func request(_ body: [String: Any], language: String) throws -> URLRequest {
        let client = ClientProfile.webSafari
        var link = URLComponents(string: ClientProfile.Host.site.rawValue + "get_panel")!
        link.queryItems = [URLQueryItem(name: "prettyPrint", value: "false"), URLQueryItem(name: "$fields", value: fields)]
        var request = URLRequest(url: link.url!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = [
            "Content-Type": "application/json", "Origin": InnerTubeAPI.site, "User-Agent": client.userAgent,
            "X-YouTube-Client-Name": client.id, "X-YouTube-Client-Version": client.version,
        ]
        var body = body
        body["context"] = ["client": ["clientName": client.name, "clientVersion": client.version, "hl": language]]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Поле 149 с номером ролика и вид панели: так параметры собирает сама страница.
    static func params(_ video: String) -> String {
        let id = Array(video.utf8), count = UInt8(clamping: id.count)
        return Data([0xAA, 0x09, count + 4, 0x0A, count] + id + [0x18, 0x02]).base64EncodedString()
    }

    // MARK: Ответ

    struct Segment: Equatable { let start: TimeInterval, text: String }

    static func read(_ answer: JSON) -> [Segment] {
        answer.all("macroMarkersPanelItemViewModel").compactMap { item in
            guard let segment = item.first("transcriptSegmentViewModel"), let text = segment["simpleText"].string,
                  let start = item["onTap", "innertubeCommand", "watchEndpoint", "startTimeSeconds"].double
                      ?? segment["timestamp"].string.flatMap(clock) else { return nil }
            let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return words.isEmpty ? nil : Segment(start: start, text: words)
        }
    }

    /// «1:02:03» в секундах.
    private static func clock(_ text: String) -> TimeInterval? {
        let parts = text.split(separator: ":").map { Double($0) }
        return parts.isEmpty || parts.contains(nil) ? nil : parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }

    /// Дольше этого последняя фраза не звучит, а в долгой тишине прошлая не висит на экране.
    private static let slowest = 9.0
    /// Крупнее реплика не поместится в две строки поверх видео.
    private static let widest = 64

    /// Кусок панели длится до десяти секунд. Делим его на реплики: время между ними по длине текста.
    static func cues(_ segments: [Segment]) -> [CaptionCue] {
        let segments = segments.sorted { $0.start < $1.start }
        return segments.indices.flatMap { index -> [CaptionCue] in
            let segment = segments[index], length = Double(segment.text.count + 1)
            let spoken = max(length / slowest, 1)
            let end = index + 1 < segments.count ? min(segments[index + 1].start, segment.start + spoken) : segment.start + spoken
            guard end > segment.start else { return [] }
            var passed = 0.0
            return phrases(segment.text).map { text in
                let from = passed / length
                passed += Double(text.count + 1)
                return CaptionCue(startTime: segment.start + (end - segment.start) * from,
                                  endTime: segment.start + (end - segment.start) * min(passed / length, 1), text: text)
            }
        }
    }

    /// Режет по знакам препинания, а где их нет, по словам.
    static func phrases(_ text: String) -> [String] {
        var phrases: [String] = [], phrase = ""
        for word in text.split(separator: " ") {
            let isFull = phrase.count + word.count + 1 > widest
            let isEnded = phrase.count >= widest / 2 && phrase.last.map { ".!?…,;:".contains($0) } == true
            if !phrase.isEmpty, isFull || isEnded { phrases.append(phrase); phrase = "" }
            phrase += (phrase.isEmpty ? "" : " ") + word
        }
        return phrase.isEmpty ? phrases : phrases + [phrase]
    }
}
