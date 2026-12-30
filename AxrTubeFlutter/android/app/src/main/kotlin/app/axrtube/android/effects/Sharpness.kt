package app.axrtube.android.effects

import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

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
     * Раз в секунду отдаёт число кадров в секунду.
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
        const val WINDOW = 1.0
        const val ENOUGH = 0.95
    }
}

/**
 * Убавляет чёткость, если телефон не успевает: частота важнее.
 * Дошли до самой низкой, а кадров не прибавилось — значит, дело не в картинке, и чёткость возвращается.
 */
class Sharpness(top: Float, private val lowest: Float = LOWEST) {
    @Volatile var scale = top
        private set
    private val meter = FrameMeter()

    /** Чёткость и частота до первого снижения. */
    private var before: Pair<Float, Int>? = null
    private var isUseless = false

    fun pause() = meter.pause()

    /** Эффект занял большую площадь: чёткость ограничена числом точек. */
    fun limit(most: Float) {
        if (scale > most) scale = max(lowest, most)
    }

    /** Возвращает частоту, когда замер готов. */
    fun watch(now: Double, granted: Int): Int? {
        val rate = meter.tick(now, granted) ?: return null
        if (!meter.isSlow || isUseless) return rate
        if (scale > lowest) {
            if (before == null) before = scale to rate
            // Точек вдвое больше — вдвое дольше: сразу берём столько, сколько телефон успеет, а не по шажку.
            val fits = scale * sqrt(rate / granted.toFloat())
            scale = max(lowest, floor(min(fits, scale - STEP) / STEP + 0.01f) * STEP)
            meter.pause()
        } else before?.let { (sharp, slow) ->
            if (rate <= slow + 5) scale = sharp
            isUseless = true
        }
        return rate
    }

    companion object {
        const val LOWEST = 1.25f

        /** С этой чёткости начинает слабый видеочип: с трёхкратной первые секунды шли бы рывками. */
        const val LIGHT = 1.5f
        private const val STEP = 0.25f
    }
}
