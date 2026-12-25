import AVFoundation
import AxrTubeCore

private let routeLog = AppLog(category: "Route")

extension RouteController {
    /// Звук из кэша отдаёт сервер внутри приложения. За долгую паузу iOS отбирает у него порт, и нажатие
    /// на наушнике включало бы тишину: плеер ждал бы полминуты и сдавался. Поэтому при каждом пуске сервер
    /// проверяется, а если его пришлось поднять, плеер сразу подключается заново с того же места.
    func reviveLocalServer() {
        guard let item = player.currentItem, let url = (item.asset as? AVURLAsset)?.url, url.host == "127.0.0.1" else { return }
        let session = engine.session, revive = revive
        session.run { [weak self, weak item] in
            guard let fresh = await revive(url), let self, let item, session.isActive, self.player.currentItem === item,
                  self.allowsPlayback, !self.isClassifyingPause, !self.isExternal else { return }
            // Играет из памяти, а порт прежний: дальше всё пойдёт само.
            if self.player.timeControlStatus == .playing, item.isPlaybackLikelyToKeepUp, fresh.port == url.port { return }
            routeLog.notice("[route] сервер кэша перезапущен, плеер подключён заново")
            self.reinstallItem(reason: "local server revived", resume: true, from: fresh)
        }
    }
}
