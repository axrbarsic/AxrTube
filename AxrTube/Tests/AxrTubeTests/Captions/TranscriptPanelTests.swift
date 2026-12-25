import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Стенограмма из панели сайта") struct TranscriptPanelTests {
    private let link = URL(string: "https://www.youtube.com/api/timedtext?v=abcdefghijk&kind=asr&lang=ru&fmt=vtt")!

    private static func page(_ segments: [(Double, String)], next: String? = nil) -> Data {
        var contents: [[String: Any]] = [["itemSectionRenderer": ["contents": segments.map { start, text in
            ["macroMarkersPanelItemViewModel": [
                "item": ["timelineItemViewModel": ["contentItems": [["transcriptSegmentViewModel": ["simpleText": text, "timestamp": "0:09"]]]]],
                "onTap": ["innertubeCommand": ["watchEndpoint": ["startTimeSeconds": start]]],
            ]]
        }]]]
        if let next { contents.append(["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": next]]]]) }
        return try! JSONSerialization.data(withJSONObject: ["content": ["engagementPanelSectionListRenderer": ["content": ["sectionListRenderer": ["contents": contents]]]]])
    }

    private func source(_ replay: YouTubeReplay) -> CaptionSource {
        CaptionSource(panel: CaptionGate(), direct: CaptionGate(), session: replay.session)
    }

    @Test func parametersMatchTheSite() {
        #expect(TranscriptPanel.params("abcdefghijk") == "qgkPCgthYmNkZWZnaGlqaxgC")
    }

    @Test func panelAnswersAndDirectAddressIsNeverAsked() async throws {
        let body = Self.page([(2.32, "Есть трубы   магистральные."), (10, "А есть котельные.")])
        let replay = YouTubeReplay { _ in .init(body: body) }
        let cues = try await source(replay).cues(link)
        #expect(cues.map(\.text) == ["Есть трубы магистральные.", "А есть котельные."] && cues.map(\.startTime) == [2.32, 10])
        #expect(replay.requested.count == 1 && replay.requested[0].path() == "/youtubei/v1/get_panel")
    }

    @Test func longTranscriptComesInPages() async throws {
        let count = Counter()
        let replay = YouTubeReplay { _ in
            count.add() == 1 ? .init(body: Self.page([(0, "Начало.")], next: "дальше")) : .init(body: Self.page([(30, "Конец.")], next: "дальше"))
        }
        #expect(try await source(replay).cues(link).map(\.text) == ["Начало.", "Конец."])
        #expect(replay.requested.count == 2)
    }

    @Test func emptyPanelFallsBackToDirectAddress() async throws {
        let replay = YouTubeReplay { request in
            request.url!.path().hasSuffix("get_panel") ? .init(body: Data("{}".utf8))
                : .init(body: Data("WEBVTT\n\n00:01.000 --> 00:02.000\nПривет".utf8))
        }
        #expect(try await source(replay).cues(link).map(\.text) == ["Привет"])
        #expect(replay.requested.count == 2)
    }

    /// Просьба подождать останавливает всё: второй адрес после неё не трогаем.
    @Test func refusalOfPanelDoesNotProvokeDirectAddress() async throws {
        let replay = YouTubeReplay { _ in .init(status: 429) }, source = source(replay)
        for _ in 0..<3 { await #expect(throws: CaptionsPaused.self) { try await source.cues(link) } }
        #expect(replay.requested.count == 1 && source.pausedUntil != nil)
    }

    /// Прежний запрет на прямой адрес не мешает панели: на телефоне он уже записан.
    @Test func oldPauseDoesNotCloseThePanel() async throws {
        let refusal = YouTubeReplay { _ in .init(status: 429) }, direct = CaptionGate()
        _ = try? await direct.data(for: URLRequest(url: link), session: refusal.session)
        let body = Self.page([(0, "Текст.")]), replay = YouTubeReplay { _ in .init(body: body) }
        let source = CaptionSource(panel: CaptionGate(), direct: direct, session: replay.session)
        #expect(try await source.cues(link).count == 1 && source.pausedUntil == nil)
    }

    @Test func longSegmentBecomesReadableCues() {
        let text = Array(repeating: "Они говорят, пока тоже вроде в порядке.", count: 5).joined(separator: " ")
        let cues = TranscriptPanel.cues([.init(start: 10, text: text), .init(start: 20, text: "Дальше."), .init(start: 60, text: "Конец")])
        #expect(cues.allSatisfy { $0.text.count <= 64 && $0.endTime > $0.startTime })
        #expect(cues.filter { $0.startTime < 20 }.map(\.text).joined(separator: " ") == text)
        #expect(zip(cues, cues.dropFirst()).allSatisfy { $0.endTime <= $1.startTime + 0.001 })
        // В долгой паузе фраза не висит до следующей.
        #expect(cues[cues.count - 2].endTime < 23)
    }

    @Test func shelfKeepsWhatWasShown() {
        let cues = [CaptionCue(startTime: 1.25, endTime: 3661.5, text: "a < b & c > d")]
        #expect(WebVTT.cues(in: WebVTT.text(cues)) == cues)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func add() -> Int { lock.withLock { value += 1; return value } }
}
