import Foundation
import Testing
@testable import AxrStreaming
@testable import AxrTube
@testable import AxrTubeCore

@Suite("Предупреждения о помехах загрузкам") @MainActor
struct DownloadWarningsTests {
    private static let megabyte: Int64 = 1024 * 1024

    private func library(free: Int64, in root: URL) -> PinnedStreamLibrary {
        let cache = StreamSegmentCache(root: root.appendingPathComponent("c"), pinnedRoot: root.appendingPathComponent("p"),
                                       minimumFreeBytes: StreamCachePolicy.freeSpaceReserve, freeSpace: { _ in free })
        return PinnedStreamLibrary(fileURL: root.appendingPathComponent("lib.json"), cache: cache)
    }

    @Test func fullPhoneTellsHowMuchToFree() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("axr-warn-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let defaults = try #require(UserDefaults(suiteName: root.lastPathComponent))
        defer { defaults.removePersistentDomain(forName: root.lastPathComponent) }
        let library = library(free: 100 * Self.megabyte, in: root)
        let service = SavedStreamService(library: library, defaults: defaults)
        let result = await withCheckedContinuation { done in
            service.downloadLightAudio(Video(id: "v", title: "", channelTitle: "")) { done.resume(returning: $0) }
        }
        #expect(result == .noSpace(missing: (512 + 256 - 100) * Self.megabyte))
        #expect(result.message?.contains("мало места") == true)
        #expect(library.entries.isEmpty)
    }

    @Test func roomyPhoneHasNothingToSay() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("axr-warn-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        // Меньше 3 ГБ, но просьбе пользователя этого хватает.
        let library = library(free: 1024 * Self.megabyte, in: root)
        #expect(await library.pin(Video(id: "v", title: "", channelTitle: ""), progress: 0, isComplete: false, light: true))
        #expect(await library.cache.missingSpace() == nil)
    }

    @Test func sameWarningIsNotRepeatedTooOften() throws {
        let name = "axr-warn-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let now = Date()
        #expect(DownloadWarnings(defaults: defaults).shouldShow(.space(missing: 1), now: now))
        let restarted = DownloadWarnings(defaults: defaults)
        #expect(!restarted.shouldShow(.space(missing: 2), now: now.addingTimeInterval(60)))
        #expect(restarted.shouldShow(.newsPaused, now: now))
        #expect(restarted.shouldShow(.space(missing: 1), now: now.addingTimeInterval(3600)))
    }

    @Test func queueNamesTheObstacle() {
        let waiting = [PinnedStream(videoId: "a", title: "", channelTitle: "", thumbnailURL: nil, duration: 1, pinnedAt: Date(),
                                    progress: 0, isComplete: false, bytes: 0)]
        var now = DownloadActivity.Now()
        now.failing = 2
        #expect(DownloadOverview(waiting, now: now, isOnline: true, wifi: .free)?.status.contains("Не скачивается: 2") == true)
        now.missingSpace = 300_000_000
        #expect(DownloadOverview(waiting, now: now, isOnline: true, wifi: .free)?.status.contains("Мало места") == true)
    }
}
