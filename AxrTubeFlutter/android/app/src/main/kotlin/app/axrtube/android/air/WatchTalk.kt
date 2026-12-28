package app.axrtube.android.air

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream
import kotlin.math.abs

/** Посылки и подпись те же, что у приложения: `air.dart` и `seal.dart`. */
object WatchTalk {
    private const val HEAD = 4
    private const val LONGEST = 64 shl 10
    private const val UNPACKED = 512 shl 10
    private const val LIFE = 5 * 60 * 1000L

    fun wrap(text: String): ByteArray {
        val packed = ByteArrayOutputStream().also { out -> GZIPOutputStream(out).use { it.write(text.toByteArray()) } }.toByteArray()
        return ByteBuffer.allocate(HEAD + packed.size).putInt(packed.size).put(packed).array()
    }

    fun sign(key: String, what: String, at: String, body: String) = hash("$key\n${hash("$key\n$what\n$at\n$body")}\n$key")

    fun isOurs(key: String, what: String, at: String, body: String, signed: String, now: Long): Boolean {
        val sent = at.toLongOrNull() ?: return false
        return abs(now - sent) <= LIFE && signed == sign(key, what, at, body)
    }

    private fun hash(text: String) =
        MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }

    /** Собирает сообщения одного гостя из кусков. */
    class Desk {
        /** Начало сообщения, которое ещё не дошло целиком. */
        var rest = ByteArray(0)
            private set

        /** [IOException] — гость говорит не по-нашему. */
        fun take(piece: ByteArray): List<String> {
            rest += piece
            val ready = mutableListOf<String>()
            while (rest.size >= HEAD) {
                val size = ByteBuffer.wrap(rest).int
                if (size !in 0..LONGEST) throw IOException("Сообщение слишком длинное")
                if (rest.size < HEAD + size) break
                val body = rest.copyOfRange(HEAD, HEAD + size)
                rest = rest.copyOfRange(HEAD + size, rest.size)
                ready += unwrap(body)
            }
            return ready
        }

        private fun unwrap(body: ByteArray): String {
            val out = ByteArrayOutputStream()
            GZIPInputStream(ByteArrayInputStream(body)).use { door ->
                val part = ByteArray(4096)
                while (true) {
                    val count = door.read(part)
                    if (count < 0) break
                    out.write(part, 0, count)
                    if (out.size() > UNPACKED) throw IOException("Сообщение слишком длинное")
                }
            }
            return out.toString("UTF-8")
        }
    }
}
