import Foundation
import Testing
@testable import AxrTubeCore

@MainActor @Suite("Полоска просмотренного")
struct WatchedLibraryTests {
    /// Все страницы берут долю отсюда, поэтому запись, правка и удаление должны доходить сами.
    @Test func followsTheOnlyStore() async {
        let store = VideoStateStore(suiteName: "watched-\(UUID().uuidString)")
        await store.save(videoId: "old", position: 30, duration: 100)
        let library = WatchedLibrary(store: store)
        await eventually { library.progress("old")?.fraction == 0.3 }
        #expect(library.progress("old")?.fraction == 0.3 && library.progress("unknown") == nil)

        await store.save(videoId: "new", position: 100, duration: 100)
        await eventually { library.progress("new") != nil }
        #expect(library.progress("new")?.isFinished == true && library.completion == ["old": false, "new": true])

        await store.clear(videoId: "new")
        await eventually { library.progress("new") == nil }
        #expect(library.progress("new") == nil)
    }
}
