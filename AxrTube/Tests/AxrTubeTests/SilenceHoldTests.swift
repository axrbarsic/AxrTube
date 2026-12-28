import Foundation
import Testing
@testable import AxrTube

@Suite("Отсрочка, пока звук молчит") @MainActor
struct SilenceHoldTests {
    @Test func asksOnceAndGivesBackWhenSoundReturns() {
        let audio = FakeAudioSystem(), hold = SilenceHold(audio)
        hold.set(true, why: "нет сети")
        hold.set(true, why: "нет сети")
        #expect(audio.backgroundTimes.count == 1)
        hold.set(false, why: "")
        #expect(audio.backgroundTimes.isEmpty)
        // Звук снова пропал: это новая пауза.
        hold.set(true, why: "ждёт данных")
        #expect(audio.backgroundTimes.count == 1)
    }

    @Test func returnsTimeOnExpiryAndDoesNotAskAgainInTheSameSilence() {
        let audio = FakeAudioSystem(), hold = SilenceHold(audio)
        hold.set(true, why: "нет сети")
        audio.expireBackgroundTime()
        #expect(audio.backgroundTimes.isEmpty)
        hold.set(true, why: "нет сети")
        #expect(audio.backgroundTimes.isEmpty)
    }

    @Test func tellsHowTheLastLaunchBroke() {
        var breath = LastBreath(version: "7", at: Date(), isPlaying: false, isOnScreen: false, silence: "нет сети", memory: 300)
        #expect(breath.verdict(current: "7") == "ролик ещё шёл, звук молчал (нет сети), свёрнуто, память 300 МБ")
        #expect(breath.verdict(current: "8") == nil)
        breath.isPlaying = true
        #expect(breath.verdict(current: "7") == "ролик ещё шёл, звук играл, свёрнуто, память 300 МБ")
        #expect(LastBreath.usedMemory > 0)
    }

    @Test func playerHoldsWhileTheNextVideoOpens() async {
        let player = EmbeddedPlayer()
        defer { player.stop() }
        #expect(player.breathed == nil)
        player.open(EmbeddedSource(id: "a", url: URL(string: "http://127.0.0.1:9/none")!, agent: "", isHLS: false, keeps: false))
        #expect(player.breathed?.isPlaying == false)
        player.stop()
        #expect(player.breathed == nil && LastBreath.load() == nil)
    }
}
