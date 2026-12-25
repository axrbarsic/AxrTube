package app.axrtube.android.effects

import kotlin.math.exp

/** Доля пути до цели за `step`: одинаково плавно при любой частоте кадров. */
internal fun share(step: Double, settle: Double) = 1 - exp(-step / settle)

/** Растягивает или сжимает ряд чисел до нужной длины. */
internal fun resample(values: FloatArray, count: Int): FloatArray {
    if (values.size < 2) return FloatArray(count) { values.firstOrNull() ?: 0f }
    return FloatArray(count) { index ->
        val place = index.toFloat() * (values.size - 1) / (count - 1)
        val low = place.toInt()
        if (low + 1 >= values.size) values.last() else values[low] + (values[low + 1] - values[low]) * (place - low)
    }
}
