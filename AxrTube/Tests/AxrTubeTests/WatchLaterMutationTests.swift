import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("Generation-bound Watch Later")
struct WatchLaterMutationTests {
    @Test("Authentication generation is checked before using the real request client")
    func staleGenerationIsRejectedWithoutNetwork() async throws {
        let api = InnerTubeAPI()
        await api.applyAuthSnapshot(.init(generation: 4, phase: .signedIn, accessToken: "fake-token", sapisid: nil))
        await #expect(throws: APIError.self) {
            try await api.addToWatchLater(videoId: "dQw4w9WgXcQ", expectedAuthGeneration: 3)
        }
        await #expect(throws: APIError.self) {
            try await api.removeFromWatchLater(videoId: "dQw4w9WgXcQ", expectedAuthGeneration: 3)
        }
        await #expect(throws: APIError.self) {
            try await api.fetchWatchLaterPage(expectedAuthGeneration: 3)
        }
        let token = try await api.bearer(generation: 4)
        #expect(token == "fake-token")
        await api.applyAuthSnapshot(.signedOut(generation: 5))
        await #expect(throws: APIError.self) {
            try await api.bearer(generation: 4)
        }
    }

    @Test("HTTP 200 without an explicit result doesn't acknowledge the command")
    func requiresConfirmation() {
        #expect(InnerTubeAPI.isConfirmed(JSON(["status": "STATUS_SUCCEEDED"])))
        #expect(InnerTubeAPI.isConfirmed(JSON(["playlistEditResults": [["playlistEditVideoAddedResultData": [:]]]])))
        #expect(!InnerTubeAPI.isConfirmed(JSON(["status": "STATUS_FAILED"])))
        #expect(!InnerTubeAPI.isConfirmed(JSON(["error": [:], "status": "STATUS_SUCCEEDED"])))
        #expect(!InnerTubeAPI.isConfirmed(JSON(["responseContext": [:]])))
    }
}
