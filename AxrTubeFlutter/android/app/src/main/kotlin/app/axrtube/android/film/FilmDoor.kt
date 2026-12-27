package app.axrtube.android.film

import java.io.IOException
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.SecureRandom
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * Обратная дорога для компьютера. Роутер бывает не пускает телевизор к компьютеру, а компьютер к телевизору пускает.
 * Поэтому компьютер звонит сам и держит несколько открытых линий, а телевизор просит по ним куски фильма.
 */
class FilmDoor {
    private val door = ServerSocket().apply { bind(InetSocketAddress(0), MOST) }
    private val lines = LinkedBlockingQueue<Socket>()
    val port: Int get() = door.localPort
    val key: String = ByteArray(16).also(SecureRandom()::nextBytes).joinToString("") { "%02x".format(it) }

    init {
        thread(name = "film-door", isDaemon = true) {
            while (!door.isClosed) {
                val line = try {
                    door.accept()
                } catch (_: IOException) {
                    continue
                }
                thread(name = "film-hello", isDaemon = true) { greet(line) }
            }
        }
    }

    /** Без ключа из подписанного и зашифрованного письма линия закрывается. */
    private fun greet(line: Socket) = try {
        line.soTimeout = PATIENCE
        line.receiveBufferSize = 1 shl 20
        if (FilmTalk.read(line.getInputStream(), key) == null || lines.size >= MOST || door.isClosed) line.close() else lines.put(line).let {}
    } catch (_: IOException) {
        line.close()
    }

    /** Свободная линия; компьютер тут же откроет следующую. */
    fun line(): Socket = lines.poll(PATIENCE.toLong(), TimeUnit.MILLISECONDS) ?: throw IOException("компьютер не отвечает")

    fun close() {
        runCatching { door.close() }
        while (true) runCatching { (lines.poll() ?: return).close() }
    }

    companion object {
        /** Вместо адреса в ссылке `axrfilm://door:1/ключ`. */
        const val HOST = "door"
        private const val MOST = 8
        private const val PATIENCE = 12_000

        @Volatile private var known: FilmDoor? = null

        /** Каждый раз новая: у нового фильма новый ключ. */
        @Synchronized fun open(): FilmDoor {
            shut()
            return FilmDoor().also { known = it }
        }

        fun of(key: String): FilmDoor? = known?.takeIf { it.key == key }

        @Synchronized fun shut() {
            known?.close()
            known = null
        }
    }
}
