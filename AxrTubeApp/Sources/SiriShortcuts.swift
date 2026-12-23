import AppIntents
import UIKit
import AxrTubeCore

/// Действие для «Команд» и Siri: открыть ролик по ссылке YouTube.
struct OpenYouTubeVideoIntent: AppIntent {
    static let title: LocalizedStringResource = "Открыть видео YouTube"
    static let description = IntentDescription("Открывает ролик или Shorts в AxrTube.")
    static let openAppWhenRun = true

    @Parameter(title: "Ссылка", description: "Ссылка на ролик YouTube, Shorts или youtu.be.")
    var url: URL

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let id = YouTubeLinkHandler.videoID(from: url), let link = AppLink.video(id) else { throw NotVideoLink() }
        await UIApplication.shared.open(link)
        return .result()
    }

    private struct NotVideoLink: Error, CustomLocalizedStringResourceConvertible {
        let localizedStringResource: LocalizedStringResource = "Это не ссылка на ролик YouTube."
    }
}

struct AxrTubeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenYouTubeVideoIntent(),
            phrases: ["Открой видео в \(.applicationName)", "Включи видео в \(.applicationName)", "Play in \(.applicationName)"],
            shortTitle: "Открыть видео",
            systemImageName: "play.rectangle"
        )
    }
}
