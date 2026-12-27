#if os(iOS)
import AVFoundation
import AxrTubeCore

private let log = AppLog(category: "AirPlay")

/// Видео на телевизоре. Обычно ролик идёт через сервер кэша внутри телефона, а телевизору он не виден,
/// поэтому прямой поток YouTube ставится ещё до выбора приёмника: первая же просьба телевизора удаётся.
extension EmbeddedPlayer {
    private var clockTime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Источник, который телевизор может взять сам.
    func suitsReceiver(_ source: EmbeddedSource) -> Bool { source.isHLS && !source.isOffline }

    /// Скорость и место важнее экранов: играет или ещё открывается и сразу заиграет.
    var isWanted: Bool { opening != nil ? opensPlaying : engine.state.isPlaying }

    // MARK: - Список приёмников

    public func pickerOpened() {
        settling?.cancel()
        silent = []
        checking = Task { await ReceiverProbe.silent() }
        guard !route.isExternal else { return }
        receiver.pickerOpened(at: time)
        log.notice("[tv] список открыт")
        switchSource()
    }

    /// Закрытый список не говорит, выбрали ли что-нибудь: это покажет только маршрут.
    public func pickerClosed() {
        let checking = checking
        settling = Task { [weak self] in
            let end = ContinuousClock.now + .seconds(12)
            while ContinuousClock.now < end, self?.route.isExternal == false {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
            }
            guard let self, !route.isExternal else { return }
            let silent = await checking?.value ?? []
            guard !Task.isCancelled, !route.isExternal else { return }
            log.notice("[tv] приёмник не подключился, молчат: \(silent.count)")
            receiver.disconnected()
            switchSource()
            self.silent = silent
            report()
            // Подсказка нужна сейчас, а не при следующем открытии экрана.
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self.silent = []; report() }
        }
    }

    public func retryReceiver() {
        guard route.isExternal, let source else { return }
        receiver.retry(now: clockTime)
        offerAgain(source)
    }

    /// Выключить и включить: только так система снова предлагает ролик приёмнику.
    private func offerAgain(_ source: EmbeddedSource) {
        player.allowsExternalPlayback = false
        load(source, at: receiver.place, plays: true)
    }

    // MARK: - Маршрут

    func receiverChanged() {
        if route.isExternal {
            losing?.cancel()
            losing = nil
            guard receiver.connected(now: clockTime, at: time) else { return }
            log.notice("[tv] выбран «\(DeviceAudioSystem.receiverName ?? "приёмник")»")
            settling?.cancel()
            returnsToPhone = false
            switchSource()
            watchReceiver()
        } else if receiver.stage != nil, receiver.stage != .preparing, losing == nil {
            // Между роликами система на миг забывает о приёмнике: верим только настоящему отключению.
            losing = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self else { return }
                losing = nil
                guard !route.isExternal else { return }
                log.notice("[tv] приёмник отключился на \(Int(receiver.place)) с")
                receiver.disconnected()
                returnsToPhone = true
                report()
            }
        }
    }

    /// Прямой адрес для телевизора, кэш для телефона. Место и пуск сохраняются.
    private func switchSource() {
        guard let source, source.keeps, suitsReceiver(source), problem == nil else { return report() }
        let isProxied = (player.currentItem?.asset as? AVURLAsset)?.url.host == "127.0.0.1"
        guard opening != nil || isProxied == receiver.needsDirect else { return report() }
        load(source, at: time, plays: isWanted)
    }

    /// Телевизор пропал, и человек сам нажал «Пуск»: дальше ролик идёт на телефоне с того же места.
    func resumesOnPhone() -> Bool {
        guard returnsToPhone, !route.isExternal, opening == nil, let source else { return false }
        returnsToPhone = false
        load(source, at: receiver.place > 0 ? receiver.place : time, plays: true)
        return true
    }

    private func watchReceiver() {
        watching?.cancel()
        watching = Task { [weak self] in
            var last: TimeInterval = -1
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, receiver.stage != nil else { return }
                guard let source, opening == nil, problem == nil else { continue }
                let now = player.currentTime().seconds, before = receiver.stage
                let step = receiver.look(
                    .init(isExternal: route.isExternal, hasPicture: player.isExternalPlaybackActive,
                          isMoving: player.timeControlStatus == .playing && now > last,
                          isWanted: isWanted, isVideo: suitsReceiver(source)),
                    at: now, now: clockTime
                )
                last = now
                switch step {
                case .none: break
                case .reopen:
                    log.notice("[tv] картинка не пошла, попытка \(receiver.attempts): открываю заново")
                    offerAgain(source)
                case .seek(let place):
                    log.notice("[tv] телевизор начал сначала, возвращаю на \(Int(place)) с")
                    await player.seek(to: CMTime(seconds: place, preferredTimescale: 600))
                }
                if receiver.stage != before {
                    log.notice("[tv] \(receiver.stage?.rawValue ?? "")")
                    report()
                }
            }
        }
    }

    /// Для экранов; `nil` — приёмника нет.
    var receiverNews: [String: Any]? {
        if !silent.isEmpty { return ["stage": "silent", "name": silent.joined(separator: "», «")] }
        guard let stage = receiver.stage else { return nil }
        return ["stage": stage.rawValue, "name": DeviceAudioSystem.receiverName ?? ""]
    }
}
#endif
