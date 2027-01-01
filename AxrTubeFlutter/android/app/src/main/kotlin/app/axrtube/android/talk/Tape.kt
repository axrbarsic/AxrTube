package app.axrtube.android.talk

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Помнит последние [size] отсчётов: из них вырезаем сказанную фразу. */
class Tape(private val size: Int) {
    private val ring = ShortArray(size)
    private var count = 0L

    @Synchronized fun clear() {
        count = 0
    }

    @Synchronized fun add(sound: FloatArray) {
        for (one in sound) ring[(count++ % size).toInt()] = (one * 32767).toInt().toShort()
    }

    /** Пишет кусок файлом WAV; `false` — он уже забыт или ещё не записан. */
    @Synchronized fun keep(from: Long, to: Long, file: File, rate: Int): Boolean {
        // Начало и конец слова тихие: берём чуть шире.
        val first = maxOf(0, (from - 200) * rate / 1000)
        val last = minOf(count, (to + 300) * rate / 1000)
        if (last <= first || first < count - size) return false
        val length = (last - first).toInt() * 2
        val bytes = ByteBuffer.allocate(44 + length).order(ByteOrder.LITTLE_ENDIAN)
        bytes.put("RIFF".toByteArray()).putInt(36 + length).put("WAVEfmt ".toByteArray()).putInt(16)
        bytes.putShort(1).putShort(1).putInt(rate).putInt(rate * 2).putShort(2).putShort(16)
        bytes.put("data".toByteArray()).putInt(length)
        for (at in first until last) bytes.putShort(ring[(at % size).toInt()])
        file.parentFile?.mkdirs()
        file.writeBytes(bytes.array())
        return true
    }
}
