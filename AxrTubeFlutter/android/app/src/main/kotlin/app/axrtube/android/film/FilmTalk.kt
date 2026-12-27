package app.axrtube.android.film

import java.io.DataInputStream
import java.io.EOFException
import java.io.InputStream
import java.security.MessageDigest

/**
 * Разговор о файле: телевизор называет разовый ключ и место, телефон отвечает длиной файла и байтами с этого места.
 * Другое место — новое соединение.
 */
object FilmTalk {
    const val SCHEME = "axrfilm"
    const val REFUSED = -1L
    private const val HELLO = "AXR1"
    private const val LONGEST = 200

    fun ask(key: String, from: Long): ByteArray = "$HELLO $key $from\n".toByteArray(Charsets.US_ASCII)

    /** Место в файле; `null`, если это не наш телевизор. */
    fun read(input: InputStream, key: String): Long? {
        val line = StringBuilder()
        while (true) {
            val next = input.read()
            if (next < 0 || line.length > LONGEST) return null
            if (next == '\n'.code) break
            line.append(next.toChar())
        }
        val (hello, asked, from) = line.split(' ').takeIf { it.size == 3 } ?: return null
        if (hello != HELLO || !MessageDigest.isEqual(asked.toByteArray(), key.toByteArray())) return null
        return from.toLongOrNull()?.takeIf { it >= 0 }
    }

    fun length(input: InputStream): Long = try {
        DataInputStream(input).readLong()
    } catch (_: EOFException) {
        REFUSED
    }
}
