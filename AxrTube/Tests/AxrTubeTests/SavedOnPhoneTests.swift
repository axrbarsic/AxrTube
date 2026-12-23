import Foundation
import Testing
@testable import AxrStreaming

@Suite("Ролик на телефоне") struct SavedOnPhoneTests {
    private func entry(_ progress: Double, complete: Bool = false, bytes: Int64 = 0) -> PinnedStream {
        PinnedStream(videoId: "v", title: "T", channelTitle: "C", thumbnailURL: nil, duration: 60, pinnedAt: Date(),
                     progress: progress, isComplete: complete, bytes: bytes)
    }

    @Test func loadingShowsItsShare() {
        #expect(SavedOnPhone(entry(0)).label == "Готовится")
        #expect(SavedOnPhone(entry(0.37)) == .loading(0.37) && SavedOnPhone(entry(0.37)).label == "Скачано 37%")
        // Сто процентов бывает только у готового.
        #expect(SavedOnPhone(entry(1)) == .loading(0.99) && SavedOnPhone(entry(.nan)) == .loading(0))
    }

    @Test func readyIsOffline() {
        #expect(SavedOnPhone(entry(1, complete: true)).label == "Офлайн")
        #expect(SavedOnPhone(entry(1, complete: true, bytes: 23_000_000)).label.hasPrefix("Офлайн · 23"))
    }
}
