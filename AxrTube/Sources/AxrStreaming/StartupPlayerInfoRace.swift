import Foundation

/// Runs two player clients concurrently and returns the first response that
/// AVPlayer can start immediately (an HLS manifest).
///
/// The iOS client often omits `hlsManifestUrl`, which used to push the tap onto
/// the long sequential fallback chain. Racing a second client keeps the first
/// frame on the fast path without waiting for the slower response.
public enum StartupPlayerInfoRace {
    private enum Slot: Sendable { case primary, secondary }

    public static func firstPlayable(
        primary: @escaping @Sendable () async throws -> PlayerInfo,
        secondary: @escaping @Sendable () async throws -> PlayerInfo
    ) async throws -> PlayerInfo {
        try await withThrowingTaskGroup(of: (Slot, Result<PlayerInfo, Error>).self) { group in
            group.addTask { (.primary, await Result { try await primary() }) }
            group.addTask { (.secondary, await Result { try await secondary() }) }

            var primaryResult: Result<PlayerInfo, Error>?
            var secondaryResult: Result<PlayerInfo, Error>?
            for try await (slot, result) in group {
                if case .success(let info) = result, info.hlsURL != nil {
                    group.cancelAll()
                    return info
                }
                switch slot {
                case .primary: primaryResult = result
                case .secondary: secondaryResult = result
                }
            }
            // No client produced HLS: keep the primary response so the existing
            // fallback chain sees the same data as before.
            if case .success(let info) = primaryResult { return info }
            if case .success(let info) = secondaryResult { return info }
            if case .failure(let error) = primaryResult { throw error }
            if case .failure(let error) = secondaryResult { throw error }
            throw CancellationError()
        }
    }
}

private extension Result where Failure == Error {
    init(catching body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}

extension InnerTubeAPI {
    /// Player info for the first frame: iOS and visionOS race, first HLS wins.
    public func fetchStartupPlayerInfo(videoId: String) async throws -> PlayerInfo {
        try await StartupPlayerInfoRace.firstPlayable(
            primary: { try await self.fetchPlayerInfo(videoId: videoId) },
            secondary: { try await self.fetchPlayerInfo(videoId: videoId, as: .visionOS) }
        )
    }

    /// То же заранее, пока человек только смотрит на карточку: спешить некуда, поэтому клиенты спрашиваются по
    /// очереди, и второй нужен, только если первый не прислал поток. Отказ YouTube второму не передаётся.
    func fetchPlayerInfoAhead(videoId: String) async throws -> PlayerInfo {
        var first: PlayerInfo?
        do {
            let info = try await fetchPlayerInfo(videoId: videoId, as: .visionOS)
            if info.hlsURL != nil { return info }
            first = info
        } catch where DownloadPace.isRefusal(error) || error is CancellationError || error is URLError {
            throw error
        } catch {}
        do { return try await fetchPlayerInfo(videoId: videoId) } catch {
            if let first, !DownloadPace.isRefusal(error) { return first }
            throw error
        }
    }

    /// Ответ для запуска одного звука: в 20 раз легче обычного. На медленной сети
    /// полные ответы двух клиентов (около 100 КБ) загружались дольше самого звука.
    ///
    /// - Parameter needsFiles: прислать и прямые файлы — запас на случай, когда HLS не отдаётся.
    /// - Parameter asAccount: можно ли при отказе спросить от имени аккаунта. Фоновой загрузке нельзя.
    public func fetchAudioPlayerInfo(videoId: String, needsFiles: Bool = false, asAccount: Bool = true) async throws -> PlayerInfo {
        let streams = needsFiles ? "hlsManifestUrl,adaptiveFormats" : "hlsManifestUrl"
        let light = "responseContext.visitorData,playabilityStatus,videoDetails,captions,streamingData(\(streams))"
        let full = "responseContext.visitorData,playabilityStatus,videoDetails,captions,streamingData"
        // Отказ одному клиенту — ещё не отказ ролику. Каждый спрашивается один раз.
        var clients: [(profile: ClientProfile, signedIn: Bool, fields: String?)] = [
            (.visionOS, false, light), (.visionOS, false, light), (.androidVR, false, full),
        ]
        clients += authToken == nil || !asAccount ? [(.iOS, false, nil)] : [(.iOS, true, nil), (.tv, true, nil)]
        var refusal: Error?
        for (index, client) in clients.enumerated() {
            // Второй раз тот же клиент спрашивается только с новым номером посетителя.
            if index == 1, visitorData != nil { continue }
            do {
                let info = try await fetchPlayerInfo(videoId: videoId, as: client.profile, signedIn: client.signedIn,
                                                     fields: client.fields)
                if info.hlsURL != nil || info.formats.contains(where: { $0.url != nil }) { return info }
            } catch {
                // Сеть подвела: другой клиент не поможет, только потратит трафик.
                if error is CancellationError || error is URLError { throw error }
                refusal = refusal ?? error
                // Номер посетителя под подозрением: с ним откажут и дальше.
                if index == 0, case APIError.ipBlocked = error { visitorData = nil }
            }
        }
        throw refusal ?? APIError.unavailable("Источник звука не найден")
    }
}
