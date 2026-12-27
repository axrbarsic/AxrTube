import Testing
@testable import AxrTube

@Suite("Видео на телевизоре")
struct ReceiverPlanTests {
    private func look(picture: Bool = false, moving: Bool = true, wanted: Bool = true, video: Bool = true) -> ReceiverPlan.Look {
        .init(isExternal: true, hasPicture: picture, isMoving: moving, isWanted: wanted, isVideo: video)
    }

    private func connected(at place: Double = 100) -> ReceiverPlan {
        var plan = ReceiverPlan()
        plan.pickerOpened(at: place)
        _ = plan.connected(now: 0, at: place)
        return plan
    }

    @Test("Прямой поток готов ещё до выбора телевизора")
    func early() {
        var plan = ReceiverPlan()
        #expect(!plan.needsDirect)
        plan.pickerOpened(at: 5)
        #expect(plan.needsDirect)
        plan.disconnected()
        #expect(!plan.needsDirect)
    }

    @Test("Телевизор молчит: две попытки, потом честная ошибка")
    func silence() {
        var plan = connected()
        #expect(plan.look(look(moving: false), at: 0, now: 5) == .none)
        #expect(plan.look(look(moving: false), at: 0, now: 13) == .reopen)
        #expect(plan.look(look(moving: false), at: 0, now: 20) == .none)
        #expect(plan.look(look(moving: false), at: 0, now: 26) == .reopen)
        #expect(plan.look(look(moving: false), at: 0, now: 39) == .none)
        #expect(plan.stage == .failed)
        #expect(plan.place == 100)
        plan.retry(now: 40)
        #expect(plan.look(look(moving: false), at: 0, now: 53) == .reopen)
    }

    @Test("Ролик начался сначала: один раз возвращаем на место")
    func rewind() {
        var plan = connected()
        #expect(plan.look(look(picture: true), at: 1, now: 3) == .seek(100))
        #expect(plan.look(look(picture: true), at: 101, now: 4) == .none)
        #expect(plan.stage == .playing)
        plan.sought(to: 10)
        #expect(plan.look(look(picture: true), at: 10, now: 5) == .none)
    }

    @Test("Колонке картинку предлагают один раз, звук не дёргается")
    func speaker() {
        var plan = connected()
        #expect(plan.look(look(), at: 101, now: 13) == .reopen)
        #expect(plan.look(look(), at: 114, now: 26) == .none)
        #expect(plan.stage == .sound)
        #expect(!plan.needsDirect)
        #expect(plan.look(look(), at: 200, now: 100) == .none)
    }

    @Test("На паузе время телевизора не идёт")
    func paused() {
        var plan = connected()
        #expect(plan.look(look(moving: false, wanted: false), at: 0, now: 60) == .none)
        #expect(plan.look(look(moving: false), at: 0, now: 65) == .none)
    }

    @Test("Следующий ролик остаётся на телевизоре")
    func next() {
        var plan = connected()
        _ = plan.look(look(picture: true), at: 101, now: 2)
        plan.opened(now: 3, at: 0)
        #expect(plan.stage == .connecting)
        #expect(plan.needsDirect)
        #expect(plan.look(look(picture: true), at: 1, now: 5) == .none)
        #expect(plan.stage == .playing)
    }
}
