import Foundation

/// Клиент YouTube, у которого можно спросить адреса потока.
public enum StreamClient: String, CaseIterable, Sendable {
    /// iOS и visionOS одновременно, побеждает первый с HLS.
    case startup
    case visionOS = "vision-os"
    case iOS = "ios"
    case iOSAccount = "ios-auth"
    case tvAccount = "tvauth"
    case tvEmbedded = "tvembedded"
    case androidVR = "android-vr"
    case android
    case mobileWeb = "mweb"
    case webSafari = "websafari"
    case webCreator = "web-creator"
    case webAccount = "web-auth"

    package func playerInfo(_ api: InnerTubeAPI, video: String) async throws -> PlayerInfo {
        switch self {
        case .startup: try await api.fetchStartupPlayerInfo(videoId: video)
        case .iOS: try await api.fetchPlayerInfo(videoId: video)
        case .iOSAccount: try await api.fetchPlayerInfo(videoId: video, signedIn: true)
        case .tvAccount: try await api.fetchPlayerInfo(videoId: video, as: .tv, signedIn: true)
        case .webCreator: try await api.fetchPlayerInfo(videoId: video, as: .studio, signedIn: true)
        case .webSafari: try await api.fetchPlayerInfo(videoId: video, as: .webSafari, signedIn: true)
        case .webAccount: try await api.fetchWebAccountPlayerInfo(videoId: video)
        case .visionOS: try await api.fetchPlayerInfo(videoId: video, as: .visionOS)
        case .androidVR: try await api.fetchPlayerInfo(videoId: video, as: .androidVR)
        case .android: try await api.fetchPlayerInfo(videoId: video, as: .android)
        case .mobileWeb: try await api.fetchPlayerInfo(videoId: video, as: .mobileWeb)
        case .tvEmbedded: try await api.fetchPlayerInfo(videoId: video, as: .embedded)
        }
    }
}

/// Источник, который можно отдать плееру.
public struct ResolvedStream: Sendable {
    public enum Kind: Int, Comparable, Sendable {
        /// Один файл 360p со звуком, качество не меняется.
        case muxed
        /// Раздельные файлы, из которых прокси собирает HLS.
        case files
        case hls

        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Key: Hashable, Sendable, CustomStringConvertible {
        public let client: StreamClient
        public let kind: Kind
        public init(client: StreamClient, kind: Kind) { self.client = client; self.kind = kind }
        public var description: String { "\(client.rawValue)/\(kind)" }
    }

    public static let webHeaders = [
        "User-Agent": ClientProfile.web.userAgent,
        "Origin": "https://www.youtube.com", "Referer": "https://www.youtube.com/",
    ]

    public let key: Key
    public let info: PlayerInfo
    public let url: URL
    public let headers: [String: String]

    public var kind: Kind { key.kind }
    /// Мастер из прямых файлов: основной для `.files`, запасной для `.hls`.
    public var fileMaster: String? { kind == .muxed ? nil : DirectFileHLS.master(formats: info.formats) }

    public var offeredHeights: Set<Int> {
        Set(fileMaster.map { HLSPlaylistText.variants(in: $0, base: url).map(\.height) } ?? [])
    }

    /// HLS из ответа, полученного мимо поиска.
    public init?(startup info: PlayerInfo) {
        guard let hls = info.hlsURL else { return nil }
        self.init(key: Key(client: .startup, kind: .hls), info: info, url: hls, headers: Self.webHeaders)
    }

    package init(key: Key, info: PlayerInfo, url: URL, headers: [String: String]) {
        self.key = key
        self.info = info
        self.url = url
        self.headers = headers
    }

    /// Всё, что можно сыграть из ответа клиента, лучшее первым.
    package static func candidates(_ info: PlayerInfo, client: StreamClient) -> [ResolvedStream] {
        var result: [ResolvedStream] = []
        func add(_ kind: Kind, _ url: URL, _ headers: [String: String] = webHeaders) {
            result.append(ResolvedStream(key: Key(client: client, kind: kind), info: info, url: url, headers: headers))
        }
        if let url = info.hlsURL { add(.hls, url) }
        if !info.video.isLive, let master = DirectFileHLS.master(formats: info.formats),
           let voice = HLSAudioVoice.entries(in: master, base: URL(fileURLWithPath: "/")).first?.url {
            add(.files, voice)
        }
        if let url = info.bestMuxedDownloadURL { add(.muxed, url, ["User-Agent": agent(for: url)]) }
        return result
    }

    /// Адрес подписан для конкретного клиента, чужой User-Agent YouTube отклоняет.
    static func agent(for url: URL) -> String {
        let client = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "c" }?.value ?? ""
        if client.hasPrefix("ANDROID") { return ClientProfile.android.userAgent }
        return client == "IOS" ? ClientProfile.iOS.userAgent : ClientProfile.web.userAgent
    }
}
