package app.axrtube.android

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

/** Раскладывает мгновение звука на полосы от басов к шипящим. Числа те же, что в версии для iPhone. */
class Spectrum(rate: Int) {
    private val window = FloatArray(SIZE) { (0.5 - 0.5 * cos(2 * PI * it / SIZE)).toFloat() }
    private val turnCos = FloatArray(SIZE / 2) { cos(2 * PI * it / SIZE).toFloat() }
    private val turnSin = FloatArray(SIZE / 2) { -sin(2 * PI * it / SIZE).toFloat() }
    private val real = FloatArray(SIZE)
    private val imaginary = FloatArray(SIZE)
    private val ranges: List<IntRange>

    init {
        val half = SIZE / 2
        val top = min(9000.0, rate * 0.45)
        fun point(band: Int) = (70.0 * (top / 70.0).pow(band.toDouble() / BANDS) / (rate.toDouble() / SIZE)).roundToInt()
        ranges = List(BANDS) { band ->
            val low = point(band).coerceIn(1, half - 1)
            low until min(max(point(band + 1), low + 1), half)
        }
    }

    /** Громкость каждой полосы, 0…1. */
    fun bands(samples: FloatArray): FloatArray {
        for (i in 0 until SIZE) {
            // Перестановка по обратному порядку бит, с неё начинается быстрое преобразование Фурье.
            real[Integer.reverse(i) ushr (32 - BITS)] = samples[i] * window[i]
        }
        imaginary.fill(0f)
        transform()
        return FloatArray(BANDS) { band ->
            val loudest = ranges[band].maxOf { real[it] * real[it] + imaginary[it] * imaginary[it] }
            // Полный размах синуса даёт 0 дБ, высокие слегка подняты: в голосе они тише.
            val level = 10 * log10(loudest / (SIZE * SIZE / 16f) + 1e-12f) + band * 0.9f
            ((level + 72) / 66).coerceIn(0f, 1f)
        }
    }

    private fun transform() {
        var half = 1
        while (half < SIZE) {
            val step = SIZE / (2 * half)
            for (start in 0 until SIZE step 2 * half) for (k in 0 until half) {
                val a = start + k
                val b = a + half
                val c = turnCos[k * step]
                val s = turnSin[k * step]
                val x = real[b] * c - imaginary[b] * s
                val y = real[b] * s + imaginary[b] * c
                real[b] = real[a] - x
                imaginary[b] = imaginary[a] - y
                real[a] += x
                imaginary[a] += y
            }
            half *= 2
        }
    }

    companion object {
        const val BANDS = 24
        private const val BITS = 10
        const val SIZE = 1 shl BITS
    }
}
