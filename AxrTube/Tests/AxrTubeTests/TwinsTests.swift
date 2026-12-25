import Foundation
import Testing
@testable import AxrModels
@testable import AxrYouTube

/// Эта версия — эталон для Flutter. Одни и те же вопросы лежат в `contracts/twins.json`, на них обе версии отвечают
/// одинаково. Новый вопрос добавляют без ответа и запускают с `AXR_RECORD=1`: ответ эталона запишется сам.
@Suite("Близнецы: одинаковые ответы с версией на Flutter")
struct TwinsTests {
    private static let file = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../contracts/twins.json").standardizedFileURL

    @Test func answersMatchTheContract() throws {
        let data = try Data(contentsOf: Self.file)
        let known = try #require(JSONSerialization.jsonObject(with: data) as? [String: [[String: Any]]])
        let fresh = known.mapValues { $0 }.reduce(into: [String: [[String: Any]]]()) { all, part in
            all[part.key] = part.value.map { ["in": $0["in"]!, "out": Self.answer(part.key, $0["in"]!)] }
        }
        if ProcessInfo.processInfo.environment["AXR_RECORD"] != nil {
            try JSONSerialization.data(withJSONObject: fresh, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                .write(to: Self.file)
            return
        }
        for (name, cases) in fresh {
            for (now, before) in zip(cases, known[name]!) { #expect(now as NSDictionary == before as NSDictionary, "\(name)") }
        }
    }

    private static func answer(_ name: String, _ input: Any) -> Any {
        let text = input as? String ?? ""
        return switch name {
        case "number": Wording.number(text) ?? NSNull()
        case "duration": Wording.duration(text).map { Int($0) } ?? NSNull()
        case "isAge": Wording.isAge(text)
        case "isViewCount": Wording.isViewCount(text)
        case "views": YouTubeMetaFormatter.views(input as? Int ?? 0)
        case "cues": lines(WebVTT.cues(in: text))
        case "panel": lines(TranscriptPanel.cues((input as? [[Any]] ?? []).map {
            .init(start: ($0[0] as? NSNumber)?.doubleValue ?? 0, text: $0[1] as? String ?? "")
        }))
        default: "неизвестный вопрос"
        }
    }

    private static func lines(_ cues: [CaptionCue]) -> [[Any]] {
        cues.map { cue in
            [cue.startTime, cue.endTime, cue.effectiveActivationTime].map { Int(($0 * 1000).rounded()) } + [cue.text]
        }
    }
}
