package app.axrtube.android.talk

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder.AudioSource
import android.media.audiofx.NoiseSuppressor
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** Микрофон, 16 кГц. Пишет в своём потоке: пока телефон думает над словами, следующие не теряются. */
class Microphone(isQuiet: Boolean, withoutNoise: Boolean) : AutoCloseable {
    @SuppressLint("MissingPermission") // Разрешение спрашивает TalkChannel.
    private val record = AudioRecord(
        AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
        maxOf(AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT), RATE),
    )
    private val gain = Gain(isQuiet)
    private val waiting = ArrayBlockingQueue<FloatArray>(MOST)
    private val cleaner = if (withoutNoise && NoiseSuppressor.isAvailable()) {
        runCatching { NoiseSuppressor.create(record.audioSessionId)?.apply { enabled = true } }.getOrNull()
    } else {
        null
    }

    @Volatile private var isOn = true

    /** Телефон говорит сам: себя не слушаем. */
    @Volatile var isMuted = false

    /** Сколько кусков потеряно: телефон не успевал. */
    @Volatile var lost = 0
        private set
    val level get() = if (isMuted) 0f else gain.level

    init {
        if (record.state == AudioRecord.STATE_INITIALIZED) record.startRecording()
        if (record.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
            record.release()
            error("микрофон занят")
        }
    }

    private val writer = thread(name = "микрофон", priority = Thread.MAX_PRIORITY) {
        val part = ShortArray(PART)
        while (isOn) {
            val count = record.read(part, 0, PART)
            if (count <= 0) {
                isOn = false
                break
            }
            if (isMuted) continue
            val sound = gain.apply(FloatArray(count) { part[it] / 32768f })
            while (!waiting.offer(sound)) {
                waiting.poll()
                lost++
            }
        }
    }

    /** Следующий кусок; `null` — пока тихо. */
    fun next(): FloatArray? = waiting.poll(200, TimeUnit.MILLISECONDS)
    val isAlive get() = isOn || waiting.isNotEmpty()

    /** Больше не пишет, но записанное ещё можно забрать. */
    fun finish() {
        isOn = false
    }

    override fun close() {
        isOn = false
        runCatching { record.stop() }
        writer.join(1000)
        cleaner?.release()
        record.release()
    }

    companion object {
        const val RATE = 16_000

        /** Кусок в 160 мс и запас в 30 секунд. */
        private const val PART = 2_560
        private const val MOST = 188
    }
}
