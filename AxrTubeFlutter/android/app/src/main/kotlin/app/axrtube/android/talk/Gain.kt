package app.axrtube.android.talk

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Выравнивает громкость: далёкий голос поднимает, близкий не даёт испортить. Шагает по 10 мс. */
class Gain(private val isQuiet: Boolean = false) {
    private var gain = 1f

    /** Громкость комнаты без речи. */
    private var floor = .002f
    private var hold = 0

    /** Громкость последнего куска, от нуля до единицы: для полоски на экране. */
    var level = 0f
        private set

    fun apply(sound: FloatArray): FloatArray {
        val out = FloatArray(sound.size)
        var loudest = 0f
        for (from in sound.indices step STEP) {
            val to = min(sound.size, from + STEP)
            var power = 0f
            var peak = 1e-5f
            for (at in from until to) {
                power += sound[at] * sound[at]
                peak = max(peak, abs(sound[at]))
            }
            val loud = sqrt(power / (to - from))
            loudest = max(loudest, loud)
            floor += (loud - floor) * if (loud < floor) .08f else .0006f
            if (loud > max(.0015f, floor * 1.8f)) hold = 18
            val isSpeech = hold-- > 0
            // В тишине не поднимаем: иначе шорохи стали бы словами.
            val goal = if (isSpeech) (TARGET / max(loud, 1e-5f)).coerceIn(.45f, if (isQuiet) 12f else 5f) else 1f
            val next = min(.93f / peak, gain + (goal - gain) * if (goal < gain) .45f else .055f)
            val start = min(.93f / peak, gain)
            for (at in from until to) out[at] = (sound[at] * (start + (next - start) * (at + 1 - from) / (to - from))).coerceIn(-1f, 1f)
            gain = next
        }
        level = min(1f, loudest * 8)
        return out
    }

    private companion object {
        const val STEP = 160
        const val TARGET = .12f
    }
}
