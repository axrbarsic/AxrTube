package app.axrtube.android.film

/**
 * После куска нечётной длины в AVI лежит лишний байт. Media3 в заголовке о нём не знает, читает следующий кусок
 * со сдвигом и отказывается от всего файла. Здесь такой байт отнесён к самому куску: все длины становятся чётными.
 */
object AviHeader {
    private const val HEAD = 8
    private const val LIST = "LIST"

    /** Трогает только заголовок: он всегда начинается с `avih`. */
    fun smooth(data: ByteArray, from: Int, size: Int) {
        if (size > HEAD && name(data, from) == "avih") walk(data, from, from + size)
    }

    private fun walk(data: ByteArray, from: Int, end: Int) {
        var at = from
        while (at + HEAD <= end) {
            var size = (0..3).fold(0) { sum, byte -> sum or ((data[at + 4 + byte].toInt() and 0xFF) shl (8 * byte)) }
            if (size < 0 || size > end - at - HEAD) return
            if (size % 2 == 1 && at + HEAD + size < end) {
                size++
                // Длина нечётная, поэтому меняется только младший бит.
                data[at + 4] = (data[at + 4] + 1).toByte()
            }
            if (name(data, at) == LIST) walk(data, at + HEAD + 4, at + HEAD + size)
            at += HEAD + size
        }
    }

    private fun name(data: ByteArray, at: Int) = String(data, at, 4, Charsets.ISO_8859_1)
}
