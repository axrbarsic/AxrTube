import AVFoundation
import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

/// Плеер целиком: отказ источника, продолжение с того же места и конец поиска.
/// Адреса `.invalid` никогда не выходят в сеть.
@Suite("Замена источника в плеере", .serialized)
@MainActor
struct PlaybackSourceSearchTests {
    private let video = Video(id: "fixture", title: "Fixture", channelTitle: "Fixture")

    private func answer(hls: Bool) -> PlayerInfo {
        let muxed = VideoFormat(label: "360p", width: 640, height: 360, fps: 30,
                                mimeType: "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"",
                                url: URL(string: "https://media.invalid/av.mp4"))
        return PlayerInfo(video: video, formats: [muxed], hlsURL: hls ? URL(string: "https://media.invalid/master.m3u8") : nil,
                          dashURL: nil, captionTracks: [], trackingURLs: nil, endCards: [])
    }

    private func player(_ replay: YouTubeReplay, _ fetch: @escaping SourceResolver.Fetch) -> PlaybackViewModel {
        let vm = PlaybackViewModel()
        vm.currentVideo = video
        vm.route.interruption.selectedItem()
        vm.sourceResolver = SourceResolver(session: replay.session) { client, id in
            defer { withExtendedLifetime(replay) {} }
            return try await fetch(client, id)
        }
        return vm
    }

    private var healthyFile: YouTubeReplay { YouTubeReplay { .init(status: $0.url?.pathExtension == "mp4" ? 200 : 404) } }

    /// Раньше ошибка пряталась под вечной крутилкой.
    @Test func searchWithoutResultShowsErrorAndStopsSpinner() async {
        let vm = player(healthyFile) { _, _ in throw APIError.unavailable("Видео недоступно") }
        defer { vm.stop(discardItem: true) }
        vm.engine.prepare()
        vm.startSourceSearch(video: video, error: nil)
        await vm.sourceSearchTask?.value
        #expect(vm.error != nil && !vm.isLoading && !vm.isPlaying)
        #expect(vm.sourceSearchTask == nil)
    }

    @Test func failedSourceIsReplacedAtTheSamePosition() async throws {
        let info = answer(hls: true)
        let vm = player(healthyFile) { client, _ in
            guard client == .startup else { throw APIError.unavailable("нет записи") }
            return info
        }
        defer { vm.stop(discardItem: true) }
        vm.playingSource = ResolvedStream(startup: info)
        vm.currentTime = 73
        vm.startSourceSearch(video: video, error: nil)
        await vm.sourceSearchTask?.value
        #expect(vm.playingSource?.kind == .muxed)
        #expect(vm.savedPositionToRestore == 73)
        #expect(vm.error == nil && vm.isLoading)
        #expect((vm.player.currentItem?.asset as? AVURLAsset)?.url.path == "/av.mp4")
        #expect(vm.availableFormats.map(\.height) == [360])
    }

    @Test func watchdogsDoNotCountOneFailureTwice() async {
        let vm = player(healthyFile) { _, _ in throw APIError.unavailable("нет записи") }
        defer { vm.stop(discardItem: true) }
        vm.playingSource = ResolvedStream(startup: answer(hls: true))
        vm.startSourceSearch(video: video, error: nil)
        vm.startSourceSearch(video: video, error: nil)
        #expect(vm.sourceAttempts.excluded().isEmpty)
        await vm.sourceSearchTask?.value
    }

    /// Файл проходит проверку, но плеер его не открывает: поиск обязан закончиться.
    @Test func sourcesThatKeepFailingEndWithError() async throws {
        let info = answer(hls: false)
        let vm = player(healthyFile) { client, _ in
            guard client == .startup else { throw APIError.unavailable("нет записи") }
            return info
        }
        defer { vm.stop(discardItem: true) }
        vm.startSourceSearch(video: video, error: nil)
        let deadline = ContinuousClock.now + .seconds(15)
        while vm.error == nil, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(vm.error != nil && !vm.isLoading)
    }
}
