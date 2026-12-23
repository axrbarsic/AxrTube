import Foundation
import os

/// Находит рабочий источник ролика до того, как о нём узнает плеер.
///
/// Клиенты YouTube опрашиваются ступенями: внутри ступени одновременно, к
/// следующей переходим, только если предыдущая не дала HLS или файлов.
/// Новый способ получить поток добавляется строкой в `ladder`.
public struct SourceResolver: Sendable {
    public struct Request: Sendable {
        public var video: String
        /// Ответ, уже полученный заранее: избавляет от запроса `/player`.
        public var known: PlayerInfo?
        public var excluded: Set<ResolvedStream.Key> = []
        public var isSignedIn = false
        /// Приёмник AirPlay не видит прокси телефона, ему нужен адрес YouTube.
        public var remotePlayback = false
        /// Первый запуск: HLS отдаётся сразу, дорожки проверит сам прокси.
        public var trustsFirstHLS = false

        public init(video: String) { self.video = video }
    }

    public typealias Fetch = @Sendable (StreamClient, String) async throws -> PlayerInfo

    private static let log = Logger(subsystem: appSubsystem, category: "SourceResolver")
    private let fetch: Fetch
    private let probe: StreamProbe

    public init(api: InnerTubeAPI) {
        self.init(session: Self.probeSession) { try await $0.playerInfo(api, video: $1) }
    }

    package init(session: TrafficSession, fetch: @escaping Fetch) {
        self.fetch = fetch
        probe = StreamProbe(session: session)
    }

    private static let probeSession: TrafficSession = {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        return TrafficSession(configuration: config)
    }()

    static func ladder(_ request: Request) -> [[StreamClient]] {
        [
            [.startup],
            request.isSignedIn ? [.tvAccount, .iOSAccount, .androidVR] : [.androidVR],
            [.mobileWeb, .webSafari, .android, .tvEmbedded],
        ]
    }

    /// Рабочий источник или ошибка, которую стоит показать.
    public func resolve(_ request: Request) async throws -> ResolvedStream {
        var spare: ResolvedStream?
        var reason: (any Error)?
        var unreachable = false

        var steps = Self.ladder(request).map { (clients: $0, known: PlayerInfo?.none) }
        // Готовый ответ мог устареть, поэтому после него тот же клиент спрашивается заново.
        if let known = request.known { steps.insert(([.startup], known), at: 0) }

        for (clients, known) in steps {
            let isFirstChoice = clients == [.startup]
            let answers = await ask(clients, request, known: known)
            try Task.checkCancellation()
            for (client, answer) in answers {
                switch answer {
                case .success(let info):
                    let candidates = ResolvedStream.candidates(info, client: client).filter {
                        !request.excluded.contains($0.key) && !(request.remotePlayback && $0.kind == .files)
                    }
                    for stream in candidates {
                        if stream.kind == .muxed, spare != nil { continue }
                        if isFirstChoice, stream.kind == .hls, request.trustsFirstHLS { return stream }
                        let verdict = await probe.check(stream)
                        try Task.checkCancellation()
                        Self.log.notice("[source] \(stream.key.description, privacy: .public): \(String(describing: verdict), privacy: .public)")
                        guard verdict == .playable else {
                            if verdict == .unreachable { unreachable = true }
                            continue
                        }
                        if stream.kind != .muxed { return stream }
                        spare = stream
                    }
                case .failure(let error):
                    Self.log.notice("[source] \(client.rawValue, privacy: .public): нет ответа")
                    // Лишние запросы с заблокированного адреса продлевают блокировку. Верим только
                    // основному клиенту: запасные просят «доказать, что вы не бот» и без неё.
                    if isFirstChoice, case APIError.ipBlocked = error { throw error }
                    if error is URLError { unreachable = true }
                    // Причину называет основной клиент, у запасных она случайна.
                    if reason == nil { reason = error }
                    // Без входа другие клиенты закрытый ролик не откроют.
                    if isFirstChoice, !request.isSignedIn, Self.isFinal(error) { throw error }
                }
            }
        }
        if let spare { return spare }
        if let reason { throw reason }
        throw unreachable ? URLError(.cannotConnectToHost) : APIError.unavailable("YouTube не отдал рабочий поток")
    }

    private static func isFinal(_ error: any Error) -> Bool {
        switch error as? APIError {
        case .unavailable, .signInRequired, .ageRestricted, .regionRestricted: true
        default: false
        }
    }

    /// Ответы ступени в порядке предпочтения клиентов.
    private func ask(_ clients: [StreamClient], _ request: Request,
                     known: PlayerInfo?) async -> [(StreamClient, Result<PlayerInfo, any Error>)] {
        if let known, let first = clients.first { return [(first, .success(known))] }
        return await withTaskGroup(of: (Int, Result<PlayerInfo, any Error>).self) { group in
            for (index, client) in clients.enumerated() {
                group.addTask {
                    do {
                        let info = try await fetch(client, request.video)
                        // Ответ про другой ролик (например, заставку) играть нельзя.
                        guard info.video.id == request.video else { throw APIError.unavailable("Ответ о другом ролике") }
                        return (index, .success(info))
                    } catch { return (index, .failure(error)) }
                }
            }
            var answers: [(Int, Result<PlayerInfo, any Error>)] = []
            for await answer in group { answers.append(answer) }
            return answers.sorted { $0.0 < $1.0 }.map { (clients[$0.0], $0.1) }
        }
    }
}
