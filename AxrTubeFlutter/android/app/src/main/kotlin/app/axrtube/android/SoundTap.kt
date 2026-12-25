package app.axrtube.android

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.audio.TeeAudioProcessor
import app.axrtube.android.effects.Place
import app.axrtube.android.effects.SoundSource
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs

/**
 * Хранит последние секунды звука для эффектов. Плеер готовит звук заранее, поэтому
 * отдаём не самый свежий кусок, а тот, который сейчас слышно.
 *
 * У вывода звука свои часы: они не совпадают с местом в ролике и после перемотки, и при открытии с середины.
 * Звук помечен этими часами, а [align] держит разницу между ними и роликом.
 */
@OptIn(UnstableApi::class)
object SoundTap : TeeAudioProcessor.AudioBufferSink, SoundSource {
    private const val CAPACITY = 1 shl 18 // больше 5 секунд при 48 кГц
    private const val FRESH_MS = 250L
    private const val SLACK_MS = 40L

    private val sound = FloatArray(CAPACITY)
    private var written = 0L
    private var channels = 2
    private var encoding = C.ENCODING_PCM_16BIT

    @Volatile override var rate = 48_000
        private set

    /** Время первого отсчёта и того куска, который сейчас придёт, по часам вывода. */
    private var startMs = 0L
    private var arrivingMs = 0L

    /** Насколько часы вывода впереди места в ролике; `null` — ещё неизвестно. */
    private var ahead: Long? = null

    /** Что слышно по часам вывода и когда это узнали. */
    private var outputMs = 0L
    private var outputAtMs = 0L

    /** Что слышно сейчас, в миллисекундах от начала ролика. Спрашивать из главного потока. */
    var heard: (() -> Long)? = null

    /** Скорость, с которой ролик идёт сейчас; 0 — стоит. Тоже только из главного потока. */
    var pace: (() -> Float)? = null

    fun place(): Place? = heard?.invoke()?.let { Place(it, pace?.invoke() ?: 0f) }

    /** Вывод сейчас передаст кусок звука, который прозвучит в `timeMs` по его часам. */
    @Synchronized
    fun arrives(timeMs: Long) {
        arrivingMs = timeMs
    }

    /** Вывод сообщил, что слышно. На паузе он молчит. */
    @Synchronized
    fun outputs(timeMs: Long, nowMs: Long) {
        outputMs = timeMs
        outputAtMs = nowMs
    }

    /** Сверяет часы: в этот миг слышно место `atMs` ролика. */
    @Synchronized
    fun align(atMs: Long, nowMs: Long, speed: Float) {
        val passed = nowMs - outputAtMs
        if (outputAtMs == 0L || passed !in 0..FRESH_MS) return
        val now = outputMs + (passed * speed).toLong() - atMs
        // Мелкое дрожание часов не должно дёргать картинку.
        if (abs(now - (ahead ?: Long.MAX_VALUE / 2)) > SLACK_MS) ahead = now
    }

    /** Для журнала: дошёл ли звук и сверены ли часы. */
    @Synchronized
    fun summary() = "отсчётов $written, частота $rate, вид $encoding, начало $startMs мс, разница часов $ahead мс"

    /** Другой плеер — другие часы. */
    @Synchronized
    fun forget() {
        ahead = null
        outputAtMs = 0
        written = 0
    }

    @Synchronized
    override fun flush(sampleRateHz: Int, channelCount: Int, encoding: Int) {
        rate = sampleRateHz
        channels = channelCount
        this.encoding = encoding
        written = 0
    }

    @Synchronized
    override fun handleBuffer(buffer: ByteBuffer) {
        if (encoding != C.ENCODING_PCM_16BIT || channels < 1) return
        if (written == 0L) startMs = arrivingMs
        val samples = buffer.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        while (samples.remaining() >= channels) {
            var sum = 0f
            repeat(channels) { sum += samples.get() }
            sound[(written % CAPACITY).toInt()] = sum / channels / 32_768f
            written++
        }
    }

    /** Заполняет `into` звуком, который закончился в момент `atMs`. Нет такого — `false`. */
    @Synchronized
    override fun read(atMs: Long, into: FloatArray): Boolean {
        val end = (atMs + (ahead ?: return false) - startMs) * rate / 1000
        val start = end - into.size
        if (start < 0 || end > written || start < written - CAPACITY) return false
        for (i in into.indices) into[i] = sound[((start + i) % CAPACITY).toInt()]
        return true
    }
}
