#if os(iOS)
import SwiftUI
import AxrTubeCore
import UIKit

/// Shared image downloader: memory cache, disk URL cache, one download per
/// URL, a few retries. A download started for a cell keeps running when the
/// cell disappears, so the next appearance gets the finished image.
final class RemoteImageLoader: @unchecked Sendable {
    static let shared = RemoteImageLoader()

    private let memory = NSCache<NSURL, UIImage>()
    private let lock = NSLock()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private var failedAt: [URL: Date] = [:]
    private let session: TrafficSession

    private init() {
        memory.totalCostLimit = 80 * 1024 * 1024
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 15
        config.httpMaximumConnectionsPerHost = 8
        session = TrafficSession(configuration: config)
    }

    /// Значки каналов и самые мелкие обложки разрешены и в боевом режиме.
    private static func purpose(_ url: URL) -> TrafficPurpose {
        let isAvatar = url.host()?.hasPrefix("yt3.") == true
        return isAvatar || url.lastPathComponent == "mqdefault.jpg" ? .thumbnail : .artwork
    }

    func cached(_ url: URL) -> UIImage? {
        memory.object(forKey: url as NSURL)
    }

    /// Боевой режим включён: уже начатые загрузки тоже останавливаются.
    func cancelTransfers() {
        session.cancelTransfers()
    }

    func image(for url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        let task: Task<UIImage?, Never> = lock.withLock {
            // A URL that just failed (e.g. a 404 maxres thumbnail) is skipped
            // for a minute so fallbacks are tried immediately.
            if let failed = failedAt[url], Date().timeIntervalSince(failed) < 60 {
                return Task { nil }
            }
            if let running = inFlight[url] { return running }
            let created = Task { [weak self] () -> UIImage? in
                guard let self else { return nil }
                let image = await self.download(url)
                self.finish(url, image: image)
                return image
            }
            inFlight[url] = created
            return created
        }
        return await task.value
    }

    private func finish(_ url: URL, image: UIImage?) {
        lock.withLock {
            inFlight[url] = nil
            // Отказ боевого режима не ошибка: после него ссылку надо пробовать сразу.
            if image == nil, PlaybackPolicy.current.allows(Self.purpose(url)) { failedAt[url] = Date() } else { failedAt[url] = nil }
        }
        if let image {
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            memory.setObject(image, forKey: url as NSURL, cost: cost)
        }
    }

    private func download(_ url: URL) async -> UIImage? {
        for attempt in 0..<3 {
            let policy = PlaybackPolicy.current, purpose = Self.purpose(url), cacheOnly = !policy.allows(purpose)
            do {
                var request = URLRequest(url: url, cachePolicy: cacheOnly ? .returnCacheDataDontLoad : .returnCacheDataElseLoad)
                // На слабой сети обложка уступает дорогу звуку.
                if policy.isCombat { request.networkServiceType = .background }
                let (data, response) = try await session.data(for: request, purpose)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                // 404/410 are final (missing size variant); retry only transient errors.
                if status == 404 || status == 410 { return nil }
                if (200..<300).contains(status), let image = UIImage(data: data) {
                    return await image.byPreparingForDisplay() ?? image
                }
            } catch {
                if cacheOnly || (error as? URLError)?.code == .cancelled { return nil }
            }
            try? await Task.sleep(for: .milliseconds(400 * (attempt + 1)))
        }
        return nil
    }
}
#endif
