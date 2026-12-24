import Foundation

public struct TrafficBlocked: Error, Equatable, Sendable {
    public let purpose: TrafficPurpose
}

/// Единственный выход приложения в сеть. `URLSession` спрятан внутри, поэтому
/// запрос нельзя отправить без назначения, мимо политики и мимо счётчика.
public struct TrafficSession: Sendable {
    /// Работа, внутри которой идут запросы: предзагрузка зовёт те же методы API,
    /// что и экран, но разрешается по своему назначению.
    @TaskLocal public static var scope: TrafficPurpose?

    public static let shared = TrafficSession(configuration: .default)

    private let raw: URLSession
    private let policy: @Sendable () -> PlaybackPolicy

    /// Тип делегата не даёт создать сессию, байты которой не считаются.
    public init(configuration: URLSessionConfiguration, delegate: TrafficMeterDelegate = .shared) {
        self.init(raw: URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil))
    }

    package init(configuration: URLSessionConfiguration, policy: @escaping @Sendable () -> PlaybackPolicy) {
        self.init(raw: URLSession(configuration: configuration, delegate: TrafficMeterDelegate.shared, delegateQueue: nil), policy: policy)
    }

    package init(raw: URLSession, policy: @escaping @Sendable () -> PlaybackPolicy = { .current }) {
        self.raw = raw
        self.policy = policy
    }

    package var configuration: URLSessionConfiguration { raw.configuration }

    public func data(for request: URLRequest, _ purpose: TrafficPurpose) async throws -> (Data, URLResponse) {
        try check(request, purpose)
        return try await TrafficJournal.watch(request.url, purpose) { try await raw.data(for: request) }
    }

    public func data(from url: URL, _ purpose: TrafficPurpose) async throws -> (Data, URLResponse) {
        try await data(for: URLRequest(url: url), purpose)
    }

    public func bytes(for request: URLRequest, _ purpose: TrafficPurpose) async throws -> (URLSession.AsyncBytes, URLResponse) {
        try check(request, purpose)
        return try await TrafficJournal.watch(request.url, purpose) { try await raw.bytes(for: request) }
    }

    public func download(from url: URL, _ purpose: TrafficPurpose) async throws -> (URL, URLResponse) {
        try check(URLRequest(url: url), purpose)
        return try await TrafficJournal.watch(url, purpose, isWhole: false) { try await raw.download(from: url) }
    }

    /// Режим сменился: то, что уже качается, тоже останавливается.
    public func cancelTransfers() {
        raw.getAllTasks { $0.forEach { $0.cancel() } }
    }

    public func finishTasksAndInvalidate() { raw.finishTasksAndInvalidate() }
    public func invalidateAndCancel() { raw.invalidateAndCancel() }

    private func check(_ request: URLRequest, _ purpose: TrafficPurpose) throws {
        // Чтение только из кэша на диске сеть не трогает.
        if request.cachePolicy == .returnCacheDataDontLoad { return }
        let policy = policy()
        for asked in [purpose, Self.scope].compactMap({ $0 }) where !policy.allows(asked) {
            throw TrafficBlocked(purpose: asked)
        }
    }
}
