package app.axrtube.android.tale

import app.axrtube.android.dub.Voice
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sqrt

/**
 * Читает текст вслух в файл: фраза за фразой, с паузами между ними. Все вызовы из одного потока.
 * От прежнего файла остаётся [from] байт, дальше дописываем.
 */
class TaleVoice(folder: String, speaker: Int, sound: File, from: Long) : AutoCloseable {
    private val voice = Voice(folder, speaker)
    private val file = RandomAccessFile(sound, "rw").apply {
        setLength(from)
        seek(from)
    }
    private var count = from / 2
    val rate get() = voice.rate

    /** [pause] — сколько молчать после фразы, миллисекунды. Пустой текст — только пауза. */
    fun say(text: String, language: String, speed: Float, steps: Int, pause: Int, speaker: Int): Map<String, Any> {
        val sound = if (text.isEmpty()) ShortArray(0) else voice.say(text, steps, speed, language, speaker)
        val whole = sound.copyOf(sound.size + rate * pause / 1000)
        val bytes = ByteBuffer.allocate(whole.size * 2).order(ByteOrder.LITTLE_ENDIAN)
        bytes.asShortBuffer().put(whole)
        file.write(bytes.array())
        val at = count * 1000 / rate
        count += whole.size
        return mapOf("at" to at, "length" to sound.size * 1000L / rate, "gaps" to gaps(sound, rate), "end" to count * 2)
    }

    override fun close() {
        file.close()
        voice.close()
    }

    companion object {
        /** Паузы внутри фразы, миллисекунды: начало и конец, подряд. По ним узнаём, где в звуке какое слово. */
        fun gaps(sound: ShortArray, rate: Int): List<Int> {
            val step = rate / 100
            val result = ArrayList<Int>()
            var start = -1
            for (place in 0 until sound.size / step) {
                var sum = 0.0
                for (index in place * step until (place + 1) * step) sum += sound[index].toDouble() * sound[index]
                if (sqrt(sum / step) <= QUIET) {
                    if (start < 0) start = place
                } else {
                    // Тишина до первого слова — не пауза.
                    if (start > 0 && place - start >= LEAST) result += listOf(start * 10, place * 10)
                    start = -1
                }
            }
            return result
        }

        private const val QUIET = .02 * Short.MAX_VALUE
        private const val LEAST = 9
    }
}
