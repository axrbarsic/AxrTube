import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

/// Библиотека во временной папке, где ролики лежат готовыми файлами.
@MainActor
final class SavedFileFixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("axr-saved-\(UUID().uuidString)")
    let library: PinnedStreamLibrary

    init() {
        library = PinnedStreamLibrary(
            fileURL: root.appendingPathComponent("lib.json"),
            cache: StreamSegmentCache(root: root.appendingPathComponent("c"), pinnedRoot: root.appendingPathComponent("p")),
            files: SavedFileStore(container: root)
        )
    }

    /// Ставит ролику звуковой файл с этим именем и возвращает ролик для плеера.
    func audio(_ id: String, title: String = "Fixture", file name: String) async throws -> Video {
        let fixture = try #require(Bundle.module.url(forResource: "progressive-audio", withExtension: "m4a"))
        let target = root.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: target.path) { try FileManager.default.copyItem(at: fixture, to: target) }
        try await library.attach(SavedFile(path: [name], kind: .audio),
                                 to: Video(id: id, title: title, channelTitle: "Tests"), savedAt: Date())
        return try #require(library.playable(id))
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}
