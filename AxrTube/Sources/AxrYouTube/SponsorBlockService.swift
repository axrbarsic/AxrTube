import Foundation

/// Рекламные вставки внутри роликов, размеченные зрителями на sponsor.ajay.app.
public actor SponsorBlockService {
    private let session: TrafficSession

    public init() {
        self.init(session: TrafficSession(configuration: .default))
    }

    package init(session: TrafficSession) {
        self.session = session
    }

    /// Пусто, если вставок нет. `nil`, если сервис не ответил: тогда надо спросить ещё раз.
    public func fetchSegments(videoId: String, categories: Set<SponsorSegment.Category>) async -> [SponsorSegment]? {
        guard !categories.isEmpty, let url = Self.address(videoId, categories) else { return [] }
        guard let (data, response) = try? await session.data(from: url, .segments),
              [200, 404].contains((response as? HTTPURLResponse)?.statusCode) else { return nil }
        // 404 — обычный ответ «для этого ролика отметок нет».
        return Self.segments(data)
    }

    static func address(_ videoId: String, _ categories: Set<SponsorSegment.Category>) -> URL? {
        let list = categories.map { "\"\($0.rawValue)\"" }.sorted().joined(separator: ",")
        var parts = URLComponents(string: "https://sponsor.ajay.app/api/skipSegments")
        parts?.queryItems = [URLQueryItem(name: "videoID", value: videoId), URLQueryItem(name: "categories", value: "[\(list)]")]
        return parts?.url
    }

    static func segments(_ answer: Data) -> [SponsorSegment] {
        struct Mark: Decodable {
            let segment: [Double]?
            let category: String?
        }
        let marks = (try? JSONDecoder().decode([Mark].self, from: answer)) ?? []
        return marks.compactMap { mark in
            guard let bounds = mark.segment, bounds.count == 2,
                  let kind = mark.category.flatMap(SponsorSegment.Category.init) else { return nil }
            return SponsorSegment(start: bounds[0], end: bounds[1], category: kind)
        }
    }
}
