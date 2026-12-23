import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@MainActor struct CombatModeTests {
    @Test func languageBeforeBitrateAndNoCrossLanguageRetry() throws {
        let base = try #require(URL(string: "https://example.org/master.m3u8"))
        let master = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",LANGUAGE="es",DEFAULT=YES,URI="itag/139/es"
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="b",LANGUAGE="ru",DEFAULT=NO,URI="itag/140/ru"
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="b",LANGUAGE="ru",DEFAULT=NO,URI="itag/139/ru-low"
        """
        var direct = VideoFormat(label: "", width: 0, height: 0, fps: 0, mimeType: "audio/mp4",
                                 url: base.appendingPathComponent("es-direct"), bitrate: 32000)
        direct.audioTrackID = "es.4"
        direct.audioIsDefault = true
        let urls = HLSAudioExtraction.combatSources(formats: [direct], masterText: master, masterURL: base,
                                                    deviceLanguages: ["ru-US"])
        #expect(urls.map(\.lastPathComponent) == ["ru-low", "ru"])
        var ru = direct
        ru.audioTrackID = "ru.0"
        ru.audioTrackName = "Русский (оригинал)"
        ru.bitrate = 128000
        ru.url = base.appendingPathComponent("ru-direct")
        let original = HLSAudioExtraction.combatSources(formats: [direct, ru], deviceLanguages: ["es"])
        #expect(original.map(\.lastPathComponent) == ["ru-direct"])
        let chosen = HLSAudioExtraction.combatSources(formats: [direct, ru], preferred: "es-MX")
        #expect(chosen.map(\.lastPathComponent) == ["es-direct"])
    }

    @Test func originalFromVariantOverridesDubbedDefault() throws {
        let base = try #require(URL(string: "https://example.org/master.m3u8"))
        let tags = Data("acont=original".utf8).base64EncodedString()
        let master = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",LANGUAGE="es",DEFAULT=YES,URI="itag/139/es"
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="b",LANGUAGE="ru",URI="itag/140/ru"
        #EXT-X-STREAM-INF:AUDIO="b",YT-EXT-AUDIO-CONTENT-ID="ru.0",YT-EXT-XTAGS="\(tags)"
        video.m3u8
        """
        let urls = HLSAudioExtraction.combatSources(formats: [], masterText: master, masterURL: base,
                                                    deviceLanguages: ["es"])
        #expect(urls.map(\.lastPathComponent) == ["ru"])
    }

    @Test func onlySeparateAudio() throws {
        let base = try #require(URL(string: "https://example.org/master.m3u8"))
        let video = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=16x9\nvideo.m3u8"
        let mixed = VideoFormat(label: "", width: 16, height: 9, fps: 1, mimeType: "video/mp4", url: base, bitrate: 1)
        #expect(HLSAudioExtraction.combatSources(formats: [mixed], masterText: video, masterURL: base).isEmpty)
        let master = video + """

        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="itag/140/high"
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="b",URI="itag/139/low"
        #EXT-X-MEDIA:TYPE=AUDIO,URI="http://example.org/insecure"
        #EXT-X-MEDIA:TYPE=VIDEO,URI="other"
        """
        let direct = VideoFormat(label: "", width: 0, height: 0, fps: 0, mimeType: "audio/mp4; codecs=\"mp4a.40.2\"", url: base, bitrate: 64000)
        var unknown = direct
        unknown.url = base.appendingPathComponent("unknown")
        unknown.bitrate = 0
        let choices = HLSAudioExtraction.combatSources(formats: [mixed, unknown, direct], masterText: master, masterURL: base)
        #expect(choices.map(\.lastPathComponent) == ["low", "high", "master.m3u8", "unknown"])
    }

    @Test func switchBackPreservesPauseAndPosition() throws {
        var settings = AppSettings()
        settings.dataSaver = .off
        settings.audioOnlyMode = false
        settings.hideShorts = false
        let vm = PlaybackViewModel()
        vm.updateSettings(settings)
        vm.currentVideo = Video(id: "combat-test", title: "fixture", channelTitle: "fixture")
        vm.engine.prepare()
        vm.currentTime = 124
        vm.pausePlayback(reason: "fixture")
        defer { vm.invalidatePlaybackWork() }
        for active in [true, false, true, false] {
            settings.combatMode = active
            vm.updateSettings(settings)
            if active { vm.setVideoWanted(true) }
            #expect(vm.isAudioOnlyMode == active)
            #expect(vm.modeResumePosition == 124)
            #expect(!vm.route.interruption.userWantsPlayback)
            let restored = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
            #expect(restored.combatMode == active)
            #expect(restored.showShorts == !active)
            #expect(restored.dataSaver == .off)
        }
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).combatMode == false)
    }
}
