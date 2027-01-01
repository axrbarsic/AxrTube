package app.axrtube.android.dub

import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Делает все фразы одинаково громкими на слух. По одному только пику они расходились на 5–11 дБ: резкий звук
 * в начале — и вся фраза выходила тихой. Тот же расчёт в `Loudness.swift`.
 */
object Loudness {
    /** Средняя громкость речи без пауз и самый высокий пик. */
    const val GOAL = .14f
    const val TOP = .9f

    /** Пауза — то, что тише самого громкого места на 30 дБ. */
    fun of(sound: FloatArray, rate: Int): Float {
        val size = maxOf(1, rate * 30 / 1000)
        val powers = FloatArray(maxOf(1, sound.size / size)) { place ->
            val to = minOf(sound.size, (place + 1) * size)
            var sum = 0f
            for (index in place * size until to) sum += sound[index] * sound[index]
            sum / maxOf(1, to - place * size)
        }
        val quiet = powers.max() * .001f
        val speech = powers.filter { it > quiet }
        return if (speech.isEmpty()) 0f else sqrt(speech.sum() / speech.size)
    }

    fun level(sound: FloatArray, rate: Int): FloatArray {
        val peak = peak(sound, 0, sound.size)
        val loud = if (sound.isEmpty()) 0f else of(sound, rate)
        if (peak == 0f || loud == 0f) return sound
        // Пики прижимаем не больше чем вдвое: сильнее уже слышно.
        val most = 2 * TOP / peak
        var gain = minOf(GOAL / loud, most)
        var result = press(sound, gain, rate)
        repeat(2) {
            val miss = GOAL / of(result, rate)
            if (miss <= 1.03f || gain >= most) return result
            gain = minOf(gain * miss, most)
            result = press(sound, gain, rate)
        }
        return result
    }

    private fun peak(sound: FloatArray, from: Int, to: Int): Float {
        var peak = 0f
        for (index in from until to) peak = maxOf(peak, abs(sound[index]))
        return peak
    }

    /** Усиливает, а вокруг пиков плавно, за 10–20 мс, убавляет. */
    private fun press(sound: FloatArray, gain: Float, rate: Int): FloatArray {
        val size = maxOf(1, rate / 200)
        val count = (sound.size + size - 1) / size
        val need = FloatArray(count) { place ->
            val peak = peak(sound, place * size, minOf(sound.size, (place + 1) * size)) * gain
            if (peak > TOP) TOP / peak else 1f
        }
        val low = FloatArray(count) { place -> (maxOf(0, place - 3)..minOf(count - 1, place + 3)).minOf { need[it] } }
        val soft = FloatArray(count) { place ->
            var sum = 0f
            for (step in -2..2) sum += low[(place + step).coerceIn(0, count - 1)]
            sum / 5
        }
        return FloatArray(sound.size) { index ->
            val place = maxOf(0f, (index + .5f) / size - .5f)
            val from = minOf(place.toInt(), count - 1)
            val next = soft[minOf(from + 1, count - 1)]
            sound[index] * gain * (soft[from] + (next - soft[from]) * (place - from))
        }
    }
}
