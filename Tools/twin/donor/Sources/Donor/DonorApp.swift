import AxrTube
import AxrTubeCore
import SwiftUI

/// Настоящие экраны версии на Swift с поддельным YouTube.
@main
struct DonorApp: App {
    @UIApplicationDelegateAdaptor private var delegate: DonorDelegate

    var body: some Scene {
        WindowGroup { DonorRoot() }
    }
}

final class DonorDelegate: NSObject, UIApplicationDelegate {
    func application(_: UIApplication, willFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Настройки macOS хранит отдельно от временной папки: прошлый прогон не должен влиять на этот.
        UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
        setvbuf(stdout, nil, _IOLBF, 0)
        do { try FakeTube.start(Script.contracts) } catch { print("нет ответов YouTube: \(error)"); exit(2) }
        Reader.start()
        return true
    }
}

struct DonorRoot: View {
    @State private var parts = Parts()

    var body: some View {
        RootView().id(parts.number)
            .environment(parts.account).environment(parts.settings).environment(parts.player).environment(parts.router)
            .environment(\.innerTubeAPI, parts.api)
            .environment(\.horizontalSizeClass, .compact)
            // Так эти части выглядят на iPhone; Mac рисует их по-своему.
            .listStyle(.insetGrouped).pickerStyle(.menu)
            .task { await Self.run({ parts = Parts() }, { parts.settings.settings.appearance = .init(rawValue: $0)! }, { parts.player.minimize() }) }
    }

    private static var isRunning = false
    private static func run(_ restart: @escaping () -> Void, _ paint: @escaping (String) -> Void, _ fold: @escaping () -> Void) async {
        guard !isRunning else { return }
        isRunning = true
        let restart = {
            UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
            restart()
        }
        await Task { await Script(restart: restart, paint: paint, fold: fold).run() }.value
    }
}

/// То же, что `AppParts` настоящего приложения.
@MainActor
final class Parts {
    let api = InnerTubeAPI(), account = AuthService(), settings = SettingsStore()
    let number = UUID()
    let player: PlayerStateStore, router: PlayerRouter

    init() {
        player = PlayerStateStore(api: api, settingsStore: settings)
        router = PlayerRouter(playerState: player, settingsStore: settings)
    }
}
