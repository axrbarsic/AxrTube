import Foundation
import os
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrTube

@Suite("Журнал приложения")
struct JournalTests {
    private func withJournal(_ limits: Journal.Limits = .init(), _ check: (Journal, URL) throws -> Void) rethrows {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("axr-journal-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try check(Journal(directory: root, limits: limits), root)
    }

    @Test func recordsSurviveRestartAndCutLine() throws {
        try withJournal { journal, root in
            journal.add(.error, "Player", "первая")
            journal.flush()
            let file = try #require(journal.files().first)
            // Сбой посреди записи.
            let handle = try FileHandle(forWritingTo: file)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(#"{"area":"Pl"#.utf8))
            try handle.close()
            let next = Journal(directory: root)
            next.add(.notice, "Player", "вторая")
            #expect(next.recent(10).map(\.text) == ["вторая", "первая"])
            #expect(next.recent(10) { $0.level == .error }.map(\.text) == ["первая"])
        }
    }

    @Test func sameLineIsCountedNotRepeated() {
        withJournal { journal, _ in
            let now = Date()
            for second in 0..<50 { journal.add(.error, "Traffic", "нет сети", at: now.addingTimeInterval(Double(second))) }
            journal.add(.notice, "App", "дальше", at: now.addingTimeInterval(51))
            let all = journal.recent(10)
            #expect(all.map(\.text) == ["дальше", "нет сети", "нет сети"])
            #expect(all[1].times == 49)
        }
    }

    @Test func noisyDayKeepsRoomForErrors() throws {
        var limits = Journal.Limits()
        limits.dayBytes = 8000
        try withJournal(limits) { journal, _ in
            for number in 0..<500 { journal.add(.notice, "Player", "строка \(number)") }
            journal.add(.error, "Player", "сбой")
            let file = try #require(journal.files().first)
            #expect(try Data(contentsOf: file).count <= 8000)
            #expect(journal.recent(1).first?.text == "сбой")
        }
    }

    @Test func oldDaysDisappearAndClearEmptiesEverything() throws {
        try withJournal { journal, root in
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let old = root.appendingPathComponent("2020-01-01.jsonl")
            try Data("{}".utf8).write(to: old)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -30 * 86_400)], ofItemAtPath: old.path)
            journal.add(.notice, "App", "запуск")
            journal.attach(Data("{}".utf8), name: "2026-crash.json")
            journal.flush()
            #expect(!FileManager.default.fileExists(atPath: old.path))
            #expect(journal.files().count == 2)
            journal.clear()
            #expect(journal.files().isEmpty)
            journal.add(.notice, "App", "снова")
            #expect(journal.recent(5).map(\.text) == ["снова"])
        }
    }

    @Test func cloudCopyIsUpdatedOnlyWhenChanged() throws {
        try withJournal { journal, root in
            let mirror = JournalMirror(from: root, to: root.appendingPathComponent("cloud"))
            journal.add(.error, "Player", "сбой")
            let first = try mirror.update(journal.files(), sent: [:])
            let file = try #require(journal.files().first), copy = mirror.target.appendingPathComponent(file.lastPathComponent + ".z")
            #expect(Array(first.keys) == [file.lastPathComponent])
            // Без изменений копия не переписывается, а пропавшая появляется снова.
            try Data([7]).write(to: copy)
            #expect(try mirror.update(journal.files(), sent: first) == first)
            #expect(try Data(contentsOf: copy) == Data([7]))
            try FileManager.default.removeItem(at: copy)
            _ = try mirror.update(journal.files(), sent: first)
            #expect(FileManager.default.fileExists(atPath: copy.path))
            let old = mirror.target.appendingPathComponent("2020-01-01.jsonl.z")
            try Data([1]).write(to: old)
            journal.add(.notice, "Player", "дальше")
            journal.flush()
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: file.path)
            #expect(try mirror.update(journal.files(), sent: first) != first)
            let restored = try (Data(contentsOf: copy) as NSData).decompressed(using: .zlib) as Data
            #expect(JournalRecord.read(restored).map(\.text) == ["сбой", "дальше"])
            #expect(!FileManager.default.fileExists(atPath: old.path))
            mirror.clear()
            #expect(!FileManager.default.fileExists(atPath: copy.path))
        }
    }

    @Test func secretsAndSignedAddressesAreRemoved() {
        let dirty = """
        https://rr3---sn-a.googlevideo.com/videoplayback/expire/1/sig/AABBCC?ip=1.2.3.4 \
        Authorization: Bearer ya29.abcDEF_123456 access_token=1//0gSecretSecret someone@example.com
        """
        let clean = JournalScrubber.clean(dirty)
        for secret in ["AABBCC", "1.2.3.4", "abcDEF", "0gSecret", "someone@"] { #expect(!clean.contains(secret)) }
        #expect(clean.contains("googlevideo.com"))
        // Обычные записи остаются как есть.
        for line in ["[open] dQw4w9WgXcQ, до него ничего", "Вход не продлён: refused(401)"] { #expect(JournalScrubber.clean(line) == line) }
        #expect(JournalScrubber.clean(String(repeating: "я", count: 9000)).count == JournalScrubber.limit)
    }

    @Test func networkVerdictsNameTheProblemOnly() {
        let url = URL(string: "https://rr3---sn-a.googlevideo.com/videoplayback?sig=1")
        #expect(TrafficJournal.server(url) == "googlevideo.com")
        #expect(TrafficJournal.verdict("a.com", .audio, code: 403, spent: .zero) == "audio a.com: ответ 403")
        #expect(TrafficJournal.verdict("a.com", .audio, code: 200, spent: .seconds(1)) == nil)
        #expect(TrafficJournal.verdict("a.com", .segments, code: 404, spent: .zero) == nil)
        #expect(TrafficJournal.verdict("a.com", .audio, code: 200, spent: .seconds(12)) == "audio a.com: ответ через 12 с")
        #expect(TrafficJournal.verdict("a.com", .audio, error: URLError(.cancelled)) == nil)
        #expect(TrafficJournal.verdict("a.com", .audio, error: URLError(.timedOut)) == "audio a.com: NSURLErrorDomain -1001")
    }

    @Test func launchAfterCrashIsNoticed() {
        #expect(LaunchMark(version: "67", isOnScreen: false).verdict(current: "67") == nil)
        #expect(LaunchMark(version: "67", isOnScreen: true).verdict(current: "67")?.contains("оборвался") == true)
        #expect(LaunchMark(version: "66", isOnScreen: true).verdict(current: "67")?.contains("обновлением") == true)
    }

    @Test @MainActor func frozenScreenIsReported() async throws {
        let seen = OSAllocatedUnfairLock(initialState: [Double]())
        let watch = HangWatch { seconds, isOver in if isOver { seen.withLock { $0.append(seconds) } } }
        watch.set(isActive: true)
        let deadline = Date().addingTimeInterval(6)
        // Главный поток занят дольше, чем проходит между двумя вопросами.
        while seen.withLock({ $0.isEmpty }), Date() < deadline {
            blockMainThread(for: 1.2)
            try await Task.sleep(for: .milliseconds(100))
        }
        watch.set(isActive: false)
        #expect(seen.withLock { $0.contains { $0 > HangWatch.noticeable } })
    }

    @MainActor private func blockMainThread(for seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {}
    }
}
