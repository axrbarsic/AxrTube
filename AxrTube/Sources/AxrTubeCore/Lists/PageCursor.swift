/// Место, с которого продолжится список. YouTube иногда возвращает уже использованный
/// код страницы; второй раз по нему не ходим, иначе подгрузка зациклится.
struct PageCursor: Sendable {
    private(set) var next: String?
    private var visited: Set<String> = []

    init(startingAt first: String? = nil) { next = first.flatMap { $0.isEmpty ? nil : $0 } }

    mutating func move(to page: String?) {
        if let next { visited.insert(next) }
        next = page.flatMap { $0.isEmpty || visited.contains($0) ? nil : $0 }
    }
}
