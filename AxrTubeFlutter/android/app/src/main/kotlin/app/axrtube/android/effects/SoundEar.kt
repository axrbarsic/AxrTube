package app.axrtube.android.effects

import app.axrtube.android.Spectrum
import java.util.TreeMap
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Звук плеера: частота и чтение куска, который закончился в указанный миг. */
interface SoundSource {
    val rate: Int
    fun read(atMs: Long, into: FloatArray): Boolean
}

/** Превращает звук в числа для эффектов. Отрезки, усиление и столбики те же, что в версии для iPhone. */
class SoundEar(private val source: SoundSource) {
    /** Громкость отрезков по 1/50 секунды за последние секунды. */
    private val loudness = TreeMap<Long, Float>()
    private val samples = FloatArray(Spectrum.SIZE)
    private var piece = FloatArray(0)
    private var spectrum: Spectrum? = null
    private var rate = 0
    private var last = -1L
    private var heard = Heard.nothing

    /** Что слышно в миг `atMs` ролика. Пока звука нет, возвращает пустое. */
    fun listen(atMs: Long): Heard {
        // Часы плеера иногда отступают на несколько миллисекунд: это не перемотка.
        if (last - atMs in 0..STUTTER) return heard
        if (atMs < last || atMs > last + JUMP) loudness.clear()
        last = atMs
        prepare()
        remember(atMs)
        val top = loudness.values.maxOrNull()
        if (top == null || !source.read(atMs, samples)) return heard.also { if (top == null) heard = Heard.nothing }
        val gain = max(top, 0.02f)
        val scale = max(0.02f, gain * 3)
        heard = Heard(
            bars = bars(atMs, gain) ?: return Heard.nothing.also { heard = it },
            wave = FloatArray(WAVE) { (samples[it * THIN] / scale).coerceIn(-1f, 1f) },
            bands = spectrum!!.bands(samples),
        )
        return heard
    }

    private fun prepare() {
        if (rate == source.rate) return
        rate = source.rate
        spectrum = Spectrum(rate)
        piece = FloatArray(rate / BINS)
        loudness.clear()
    }

    private fun remember(atMs: Long) {
        val now = atMs / BIN_MS
        // Первый раз хватит того, что видно на экране, дальше отрезки прибавляются по одному.
        for (bin in max(now - WINDOW_MS / BIN_MS, 0) until now) {
            if (bin in loudness || !source.read((bin + 1) * BIN_MS, piece)) continue
            var sum = 0f
            for (value in piece) sum += value * value
            loudness[bin] = min(sqrt(sum / piece.size), 1f)
        }
        loudness.headMap(now - GAIN_MS / BIN_MS).clear()
    }

    private fun bars(atMs: Long, gain: Float): FloatArray? {
        var hits = 0
        val bars = FloatArray(BARS) { bar ->
            val from = atMs - WINDOW_MS + WINDOW_MS.toDouble() * bar / BARS
            var place = from
            var value = 0f
            while (place < from + WINDOW_MS.toDouble() / BARS) {
                loudness[(place / BIN_MS).toLong()]?.let {
                    value = max(value, it)
                    hits++
                }
                place += BIN_MS
            }
            min(1f, value / gain)
        }
        return bars.takeIf { hits >= 3 }
    }

    companion object {
        const val BARS = 56
        const val WAVE = 128
        private const val THIN = Spectrum.SIZE / WAVE
        private const val BINS = 50
        private const val BIN_MS = 1000L / BINS
        private const val WINDOW_MS = 2000L
        private const val GAIN_MS = 10_000L
        private const val JUMP = 1500L
        private const val STUTTER = 100L
    }
}
