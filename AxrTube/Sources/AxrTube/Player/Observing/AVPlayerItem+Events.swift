import AVFoundation

extension AVPlayerItem {
    /// Состояние элемента до первого окончательного: готов или отказал.
    var statusStream: AsyncStream<Status> {
        changes(of: \.status) { ($0.status, isLast: $0.status != .unknown) }
    }

    /// У части потоков длина неизвестна даже в готовом элементе и появляется позже.
    var firstValidDurationStream: AsyncStream<TimeInterval> {
        changes(of: \.duration) { item in
            let seconds = item.duration.seconds
            return seconds.isFinite && seconds > 0 ? (seconds, isLast: true) : nil
        }
    }

    private func changes<Value, Result: Sendable>(
        of path: KeyPath<AVPlayerItem, Value> & Sendable,
        read: @escaping @Sendable (AVPlayerItem) -> (Result, isLast: Bool)?
    ) -> AsyncStream<Result> {
        AsyncStream { stream in
            let observation = observe(path, options: .initial) { item, _ in
                guard let (value, isLast) = read(item) else { return }
                stream.yield(value)
                if isLast { stream.finish() }
            }
            stream.onTermination = { _ in observation.invalidate() }
        }
    }
}
