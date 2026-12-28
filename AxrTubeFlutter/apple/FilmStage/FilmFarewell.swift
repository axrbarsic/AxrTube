import Foundation
#if os(macOS)
import VLCKit
#else
import MobileVLCKit
#endif

/// Прощание со старым плеером. Удаляясь, он ждёт свою картинку, а она — главный поток: удались он в главном потоке,
/// приложение замерло бы навсегда. «Стоп» при этом лишь просьба, и свои новости плеер шлёт в главный поток ещё долго.
/// Поэтому держим его, пока он не остановится и главный поток не отпустит его совсем, и удаляем в стороне.
enum FilmFarewell {
    private struct Held: @unchecked Sendable {
        let player: VLCMediaPlayer
        var isStopped: Bool { [.stopped, .ended, .error].contains(player.state) }
    }

    private static let side = DispatchQueue(label: "axrtube.film.farewell", qos: .utility, attributes: .concurrent)

    @MainActor
    static func bid(_ player: VLCMediaPlayer) {
        player.delegate = nil
        player.drawable = nil
        let held = Held(player: player)
        // Остановка ждёт сеть, а торрент может молчать: экран при этом замирать не должен.
        side.async {
            held.player.stop()
            wait(for: held, turns: 0)
        }
    }

    private static func wait(for held: Held, turns: Int) {
        side.asyncAfter(deadline: .now() + 0.25) {
            guard held.isStopped else { return wait(for: held, turns: 0) }
            guard turns < 8 else { return }
            // Последние новости уже в очереди главного потока: даём им пройти, а погашенный ими экран возвращаем.
            DispatchQueue.main.async { MainActor.assumeIsolated { ScreenHold.renew() } }
            wait(for: held, turns: turns + 1)
        }
    }
}
