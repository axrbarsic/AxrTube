package app.axrtube.android.effects.words

import app.axrtube.android.effects.share
import kotlin.math.max
import kotlin.math.min

/** Что происходит с «Морем слов»: какая фраза поднялась, какое слово звучит и где палец. */
class SeaState {
    /** Две стаи искр: пока одна осыпается, другая уже складывает следующую фразу. */
    class Flock {
        /** Сколько секунд назад фраза пошла вверх. */
        var age = 100f
            internal set

        /** Сколько секунд назад её отпустили; меньше нуля — ещё держится. */
        var fallen = 100f
            internal set

        /** Звучащее слово, плавно. */
        var word = -1f
            internal set
        internal var goal = -1f
    }

    val flocks = arrayOf(Flock(), Flock())
    var current = 0
        private set

    /** Палец разгоняет искры: место на экране и сила. */
    val touch = FloatArray(3)
    private var isTouched = false
    var time = 0.0
        private set
    var step = 0.0
        private set
    private var restless = 0.0

    val isSettled get() = restless <= 0 && !isTouched

    /** Новая фраза встаёт на место прежней. Возвращает стаю, которой её отдать. */
    fun raise(): Int {
        scatter()
        current = 1 - current
        flocks[current] = Flock().apply {
            age = 0f
            fallen = -1f
        }
        restless = 3.0
        return current
    }

    /** Фразу дочитали: она распадается на искры. */
    fun scatter() {
        if (flocks[current].fallen >= 0) return
        flocks[current].fallen = 0f
        restless = 4.0
    }

    fun say(word: Int?) {
        val goal = (word ?: -1).toFloat()
        if (flocks[current].goal == goal) return
        flocks[current].goal = goal
        restless = 3.0
    }

    fun touch(x: Float, y: Float) {
        touch[0] = x
        touch[1] = y
        isTouched = true
    }

    fun release() {
        isTouched = false
        restless = 3.0
    }

    fun advance(elapsed: Double) {
        step = elapsed.coerceIn(0.0, 1.0 / 30)
        time += step
        restless = max(0.0, restless - step)
        for (flock in flocks) {
            flock.age = min(flock.age + step.toFloat(), 100f)
            if (flock.fallen >= 0) flock.fallen = min(flock.fallen + step.toFloat(), 100f)
            flock.word += (flock.goal - flock.word) * share(step, 0.05).toFloat()
        }
        touch[2] += ((if (isTouched) 1 else 0) - touch[2]) * share(step, 0.06).toFloat()
    }
}
