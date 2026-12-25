package app.axrtube.android.effects

import kotlin.math.max
import kotlin.math.roundToInt

/** Считает, сколько кадров вышло на самом деле. */
class FrameMeter {
    private var frames = 0
    private var began: Double? = null
    private var slowWindows = 0

    /** Не успевает уже второй раз подряд: один сбой ещё ничего не значит. */
    val isSlow get() = slowWindows >= 2

    /** Рисование остановили: простой не должен считаться медленной работой. */
    fun pause() {
        frames = 0
        began = null
        slowWindows = 0
    }

    /**
     * Раз в три секунды отдаёт число кадров в секунду.
     * @param granted сколько кадров даёт сам экран. Если он замедлился, эффект не виноват.
     */
    fun tick(now: Double, granted: Int): Int? {
        val start = began ?: return null.also { began = now }
        frames++
        val passed = now - start
        if (passed < WINDOW) return null
        val rate = (frames / passed).roundToInt()
        slowWindows = if (rate < granted * ENOUGH) slowWindows + 1 else 0
        frames = 0
        began = now
        return rate
    }

    private companion object {
        const val WINDOW = 3.0
        const val ENOUGH = 0.95
    }
}

/**
 * Убавляет чёткость, если телефон не успевает: частота важнее.
 * Не прибавилось кадров — значит, дело не в картинке, и чёткость возвращается.
 */
class Sharpness(top: Float, private val lowest: Float = 1.5f) {
    @Volatile var scale = top
        private set
    private val meter = FrameMeter()

    /** Чёткость и частота до первого снижения. */
    private var before: Pair<Float, Int>? = null
    private var isUseless = false

    fun pause() = meter.pause()

    /** Возвращает частоту, когда замер готов. */
    fun watch(now: Double, granted: Int): Int? {
        val rate = meter.tick(now, granted) ?: return null
        if (!meter.isSlow) return rate
        before?.let { (sharp, slow) ->
            if (rate <= slow + 5) {
                scale = sharp
                before = null
                isUseless = true
            }
        }
        if (!isUseless && scale > lowest) {
            if (before == null) before = scale to rate
            scale = max(lowest, scale - 0.5f)
            meter.pause()
        }
        return rate
    }
}
