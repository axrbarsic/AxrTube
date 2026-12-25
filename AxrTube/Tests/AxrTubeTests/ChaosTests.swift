import AVFoundation
import Foundation
import Testing
@testable import AxrTube
@testable import AxrModels

/// Ломает плеер нарочно и наугад: звонки, наушники, телевизор, отказы системы и нажатия в любом порядке.
/// Проверяются не отдельные случаи, а обещания, верные всегда. Порядок задаёт номер, поэтому найденный сбой повторяется.
/// Больше прогонов: `AXR_CHAOS=<первый номер>:<сколько>`.
@Suite("Нарочные поломки") @MainActor struct ChaosTests {
    struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    enum Step: CaseIterable {
        case play, pause, call, callEnds, callEndsQuietly, hint, hintEnds, tvOn, tvLost, headsetOn, headsetLost
        case servicesLost, servicesReset, refuse, allow
    }

    nonisolated static var seeds: [UInt64] {
        let asked = ProcessInfo.processInfo.environment["AXR_CHAOS"]?.split(separator: ":").compactMap { UInt64($0) } ?? []
        return asked.count == 2 ? Array(asked[0]..<asked[0] + asked[1]) : Array(1...24)
    }

    @Test(arguments: seeds) func promisesHoldInAnyOrder(seed: UInt64) async throws {
        let f = try await RouteFixture(position: 1)
        defer { f.close() }
        f.vm.loopsCurrentItem = true
        var dice = Dice(state: seed), story: [String] = []
        /// Пользователь сам остановил звук: без нового нажатия играть нельзя нигде.
        var isStopped = false
        /// Звук ушёл с телевизора: сам он может вернуться только на телевизор, но не на динамик телефона.
        var isLeftOnTV = false
        var mustBeSilent: Bool { isStopped || isLeftOnTV && f.audio.airPlayPort == nil }
        for _ in 0..<30 {
            let step = Step.allCases.randomElement(using: &dice)!
            story.append("\(step)")
            let wasOnTV = f.audio.airPlayPort != nil
            perform(step, f)
            switch step {
            case .play: (isStopped, isLeftOnTV) = (false, false)
            case .pause: isStopped = true
            case .tvLost where wasOnTV: isLeftOnTV = true
            case .call: #expect(f.vm.player.rate == 0, "звонок не остановил звук: \(seed) \(story)")
            default: break
            }
            if Bool.random(using: &dice) { try await Task.sleep(for: .milliseconds(Int.random(in: 1...60, using: &dice))) }
            if mustBeSilent { #expect(f.vm.player.rate == 0, "звук включился сам: \(seed) \(story)") }
        }
        await f.settle()
        if mustBeSilent { #expect(!f.vm.isPlaying && f.vm.player.rate == 0, "звук включился сам: \(seed) \(story)") }

        // Что бы ни было раньше, одного нажатия «Пуск» в исправной системе достаточно.
        perform(.allow, f)
        if f.route.interruption.mediaServicesAreLost { perform(.servicesReset, f) }
        f.route.userPlay(reason: "chaos end")
        let from = f.vm.player.currentTime().seconds
        do {
            try await f.wait { f.vm.isPlaying && f.vm.player.rate > 0 && f.vm.player.currentTime().seconds != from }
        } catch {
            Issue.record("«Пуск» не вернул звук: \(seed) \(story) | \(PlaybackPromises.scene(f.vm))")
        }
    }

    private func perform(_ step: Step, _ f: RouteFixture) {
        switch step {
        case .play: f.route.userPlay(reason: "chaos")
        case .pause: f.route.userPause(reason: "chaos")
        case .call: f.audio.send(.interruptionBegan(routeDisconnected: false))
        case .callEnds: f.audio.send(.interruptionEnded(shouldResume: true))
        case .callEndsQuietly: f.audio.send(.interruptionEnded(shouldResume: false))
        case .hint: f.audio.send(.silenceHintBegan)
        case .hintEnds: f.audio.send(.silenceHintEnded)
        case .tvOn: f.audio.moveRoute(to: "tv", .deviceAdded)
        case .tvLost: if f.audio.airPlayPort != nil { f.audio.moveRoute(to: nil, .deviceLost) }
        case .headsetOn: f.audio.moveRoute(to: f.audio.airPlayPort, .deviceAdded)
        case .headsetLost: if f.audio.airPlayPort == nil { f.audio.moveRoute(to: nil, .deviceLost) }
        case .servicesLost: f.audio.send(.mediaServicesLost)
        case .servicesReset: f.audio.send(.mediaServicesReset)
        case .refuse: f.audio.allowsActivation = { _ in false }
        case .allow: f.audio.allowsActivation = { _ in true }
        }
    }
}
