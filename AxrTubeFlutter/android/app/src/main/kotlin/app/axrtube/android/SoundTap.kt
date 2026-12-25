package app.axrtube.android

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.audio.TeeAudioProcessor
import app.axrtube.android.effects.SoundSource
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Хранит последние секунды звука для эффектов. Плеер готовит звук заранее, поэтому
 * отдаём не самый свежий кусок, а тот, который сейчас слышно.
 */
@OptIn(UnstableApi::class)
object SoundTap : TeeAudioProcessor.AudioBufferSink, SoundSource {
    private const val CAPACITY = 1 shl 18 // больше 5 секунд при 48 кГц

    private val sound = FloatArray(CAPACITY)
    private var written = 0L
    private var channels = 2
    private var encoding = C.ENCODING_PCM_16BIT

    @Volatile override var rate = 48_000
        private set

    /** Место в ролике, где начался отсчёт. */
    @Volatile var startMs = 0L

    /** Что слышно сейчас, в миллисекундах от начала ролика. Спрашивать из главного потока. */
    var heard: (() -> Long)? = null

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
        val end = (atMs - startMs) * rate / 1000
        val start = end - into.size
        if (start < 0 || end > written || start < written - CAPACITY) return false
        for (i in into.indices) into[i] = sound[((start + i) % CAPACITY).toInt()]
        return true
    }
}
