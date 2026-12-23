/// Замечает вход и выход из аккаунта. Обновление ключа посреди сеанса — не событие.
struct AccountWatch {
    enum Change { case none, entered, left }

    private(set) var generation: UInt64?
    private(set) var isSignedIn = false
    /// Ключ может появиться позже самого входа: при запуске он сначала обновляется.
    private(set) var hasKey = false

    /// `nil`, если это состояние уже учтено или устарело.
    mutating func accept(_ snapshot: AuthSessionSnapshot) -> Change? {
        if let generation, snapshot.generation <= generation { return nil }
        let hadKey = hasKey
        (generation, isSignedIn, hasKey) = (snapshot.generation, snapshot.isSignedIn, snapshot.accessToken != nil)
        return hadKey == hasKey ? Change.none : hasKey ? .entered : .left
    }
}
