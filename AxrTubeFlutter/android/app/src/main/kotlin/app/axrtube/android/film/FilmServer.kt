package app.axrtube.android.film

import android.os.SystemClock
import java.io.BufferedInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.SecureRandom
import java.util.Collections
import java.util.concurrent.Executors

/** Отдаёт телевизору один файл с любого места. Открыт только в сети телевизора и только тому, кто знает ключ. */
class FilmServer(address: InetAddress, private val open: () -> FilmReader) {
    private val door = ServerSocket().apply { bind(InetSocketAddress(address, 0), WAITING) }
    private val films = Collections.synchronizedSet(mutableSetOf<FilmReader>())
    private val guests = Collections.synchronizedSet(mutableSetOf<Socket>())
    private val hands = Executors.newCachedThreadPool { Thread(it, "film").apply { isDaemon = true } }
    @Volatile private var heard = SystemClock.elapsedRealtime()

    /** Сколько телевизор ничего не читал. */
    val silence: Long get() = SystemClock.elapsedRealtime() - heard
    val port: Int get() = door.localPort
    val key: String = ByteArray(16).also(SecureRandom()::nextBytes).joinToString("") { "%02x".format(it) }

    init {
        hands.execute(::welcome)
    }

    private fun welcome() {
        while (!door.isClosed) {
            val guest = try {
                door.accept()
            } catch (_: IOException) {
                continue
            }
            if (guests.size >= MOST) {
                guest.close()
                continue
            }
            guests += guest
            hands.execute {
                try {
                    guest.use(::serve)
                } catch (_: IOException) {
                    // Телевизор перемотал или закрыл фильм.
                } finally {
                    guests -= guest
                }
            }
        }
    }

    private fun serve(guest: Socket) {
        guest.soTimeout = 10_000
        guest.sendBufferSize = 1 shl 20
        val from = FilmTalk.read(BufferedInputStream(guest.getInputStream()), key)
        val answer = DataOutputStream(guest.getOutputStream())
        if (from == null) return answer.writeLong(FilmTalk.REFUSED)
        val film = open().also(films::add)
        try {
            answer.writeLong(film.length)
            answer.flush()
            val part = ByteArray(PART)
            var at = from
            while (true) {
                val count = film.read(at, part, 0, part.size)
                if (count < 0) break
                answer.write(part, 0, count)
                at += count
                heard = SystemClock.elapsedRealtime()
            }
        } finally {
            films -= film
            film.close()
        }
    }

    fun close() {
        runCatching { door.close() }
        synchronized(guests) { guests.toList() }.forEach { runCatching { it.close() } }
        // Иначе раздача так и ждала бы кусок, который уже никому не нужен.
        synchronized(films) { films.toList() }.forEach { runCatching { it.close() } }
        hands.shutdown()
    }

    private companion object {
        const val WAITING = 8
        const val MOST = 8
        const val PART = 256 * 1024
    }
}
