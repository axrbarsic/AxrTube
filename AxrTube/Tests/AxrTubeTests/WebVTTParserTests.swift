import Foundation
import Testing
@testable import AxrModels
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Субтитры WebVTT")
struct WebVTTParserTests {
    private func cues(_ blocks: String...) -> [CaptionCue] {
        WebVTT.cues(in: (["WEBVTT"] + blocks).joined(separator: "\n\n") + "\n")
    }

    @Test(arguments: [
        ("<c>Привет</c> <b>мир</b>", "Привет мир"), ("A &amp; B &lt;C&gt;", "A & B <C>"),
        ("&quot;цитата&quot;", "\"цитата\""),
    ])
    func textIsCleaned(raw: String, clean: String) {
        #expect(cues("00:00:01.000 --> 00:00:03.000\n\(raw)").map(\.text) == [clean])
    }

    @Test func timesAndOrder() {
        #expect(cues().isEmpty)
        let found = cues("имя\n01:02:03.000 --> 01:02:05.500 align:start size:95%\nпозже", "00:00:01.000 --> 00:00:02.000\nраньше")
        #expect(found.map(\.text) == ["раньше", "позже"])
        #expect(found.map(\.startTime) == [1, 3723] && found.map(\.endTime) == [2, 3725.5])
    }

    @Test func linesOfOneCueStayTogether() {
        let text = cues("00:00:01.000 --> 00:00:05.000\nодин\nдва").first?.text ?? ""
        #expect(text.contains("один") && text.contains("два"))
    }

    @Test func wordMarksBecomeActivationTime() {
        let cue = cues("00:00:01.000 --> 00:00:04.000\n<00:00:01.500>слово <00:00:02.000>за <00:00:02.200>словом").first
        #expect(cue?.text == "слово за словом")
        #expect(abs((cue?.activationTime ?? 0) - 2) < 0.0001)
    }

    @Test("Legacy cached cue JSON decodes without word activation metadata")
    func legacyCueJSONStillDecodes() throws {
        let data = Data(#"{"startTime":1,"endTime":3,"text":"Legacy"}"#.utf8)
        let cue = try JSONDecoder().decode(CaptionCue.self, from: data)

        #expect(cue.text == "Legacy")
        #expect(cue.activationTime == nil)
        #expect(cue.effectiveActivationTime == 1)
    }

    @Test("YouTube whitespace service line does not drop the first real cue")
    func leadingServiceLinePreservesFirstCue() {
        let vtt = """
        WEBVTT
        Kind: captions
        Language: en

        00:00:00.000 --> 00:00:02.149 align:start position:0%
        \u{20}
        Kimi<00:00:00.400><c> K3</c><00:00:00.600><c> just</c><00:00:00.700><c> is</c>
        """

        let cues = WebVTT.cues(in: vtt)

        #expect(cues.count == 1)
        #expect(cues[0].startTime == 0)
        #expect(cues[0].endTime == 2.149)
        #expect(cues[0].text == "Kimi K3 just is")
        #expect(abs((cues[0].activationTime ?? 0) - 0.5) < 0.0001)
    }

    @Test("YouTube word-timed roll-up keeps only new tails and safe activation times")
    func wordTimedRollupIsNormalized() {
        let vtt = """
        WEBVTT

        00:00:00.000 --> 00:00:02.149 align:start position:0%
        \u{20}
        Kimi<00:00:00.400><c> K3</c><00:00:00.960><c> just</c><00:00:01.920><c> is</c>

        00:00:02.149 --> 00:00:02.159 align:start position:0%
        Kimi K3 just is
        \u{20}

        00:00:02.159 --> 00:00:04.550 align:start position:0%
        Kimi K3 just is
        really<00:00:02.480><c> a</c><00:00:03.360><c> historic</c><00:00:03.919><c> launch</c>
        """

        let cues = WebVTT.cues(in: vtt)

        #expect(cues.count == 5)
        #expect(cues.map(\.text) == ["Kimi K3", "just", "is", "really a", "historic launch"])
        #expect(zip(cues.compactMap(\.activationTime), [0.2, 0.96, 1.92, 2.28, 3.719])
            .allSatisfy { abs($0 - $1) < 0.0001 })
        #expect(zip(cues.map(\.endTime), [0.96, 1.92, 2.28, 3.719, 4.55])
            .allSatisfy { abs($0 - $1) < 0.0001 })
        #expect(cues.map(\.startTime) == [0, 0.96, 1.92, 2.159, 3.36])
        #expect(!cues.contains { $0.endTime - $0.startTime <= 0.05 })
    }

    @Test("Deterministic spoken roll-up fixture covers several minutes without gaps or duplicates")
    func multiMinuteSpokenRollupFixture() {
        var blocks = ["WEBVTT", "Kind: captions", "Language: en", ""]
        for index in 0..<24 {
            let start = Double(index * 10)
            let end = start + 9.99
            blocks.append("\(vttTime(start)) --> \(vttTime(end)) align:start position:0%")
            blocks.append(
                "We<\(vttMarker(start + 0.35))><c> discuss</c>" +
                "<\(vttMarker(start + 0.9))><c> a</c>" +
                "<\(vttMarker(start + 1.4))><c> concrete</c>" +
                "<\(vttMarker(start + 2.1))><c> software</c>" +
                "<\(vttMarker(start + 2.8))><c> result</c>"
            )
            blocks.append("")
            blocks.append("\(vttTime(end)) --> \(vttTime(end + 0.01))")
            blocks.append("We discuss a concrete software result")
            blocks.append("")
        }

        let cues = WebVTT.cues(in: blocks.joined(separator: "\n"))

        #expect(cues.count > 20)
        #expect((cues.last?.endTime ?? 0) >= 239)
        #expect(cues.allSatisfy { !$0.text.localizedCaseInsensitiveContains("music") })
        #expect(Set(cues.map { "\($0.startTime)|\($0.text)" }).count == cues.count)
        #expect(cues.allSatisfy {
            $0.effectiveActivationTime >= $0.startTime
                && $0.effectiveActivationTime <= $0.endTime
                && $0.effectiveActivationTime - $0.startTime <= 0.81
        })
        #expect(zip(cues.dropLast(), cues.dropFirst()).allSatisfy {
            abs($0.endTime - $1.effectiveActivationTime) < 0.0001
        })
    }

    private func vttTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = time - Double(minutes * 60)
        return String(format: "00:%02d:%06.3f", minutes, seconds)
    }

    private func vttMarker(_ time: TimeInterval) -> String {
        "<\(vttTime(time))>"
    }
}
