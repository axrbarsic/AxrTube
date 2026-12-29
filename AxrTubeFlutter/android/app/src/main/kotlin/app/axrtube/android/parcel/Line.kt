package app.axrtube.android.parcel

import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.net.Socket
import java.nio.ByteBuffer
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.thread
import kotlin.concurrent.withLock

/** Беда, которую показывают человеку словами. [isFinal] — само не пройдёт: повторять без человека незачем. */
class Trouble(val text: String, val isFinal: Boolean = false) : IOException(text) {
    val isLost get() = text == LOST

    companion object {
        private const val LOST = "Связь прервалась"
        fun lost() = Trouble(LOST)
    }
}

enum class Kind { HELLO, OFFER, NEED, FILE, DATA, PACKED, END, ALL, GOT, FINISHED, FAIL, BEAT, WAIT }

/**
 * Разговор двух устройств: сообщения вида «род, длина, содержимое», зашифрованные записями. То же самое умеют iPhone и
 * Mac (`apple/Courier`), поэтому менять можно только вместе. Слушает один поток, говорить могут несколько.
 */
class Line(private val socket: Socket, private val secret: Secret, private val isCaller: Boolean, private val patience: Int = 15_000) {
    private val lock = ReentrantLock()
    private val words = ByteArrayOutputStream(PIECE + 1024)
    private lateinit var seal: Seal
    private lateinit var input: DataInputStream
    private lateinit var output: DataOutputStream
    private var plain = ByteArray(0)
    private var at = 0

    @Volatile private var saidAt = System.nanoTime()
    @Volatile private var trouble: Trouble? = null

    /** Приветствие — единственное, что идёт открыто. */
    fun open() = attempt {
        socket.tcpNoDelay = true
        // Молчит дольше — связи нет, даже если система этого ещё не заметила.
        socket.soTimeout = patience
        input = DataInputStream(socket.getInputStream().buffered(1 shl 16))
        output = DataOutputStream(socket.getOutputStream())
        val mine = Greeting()
        output.write(mine.text)
        output.flush()
        val other = ByteArray(Greeting.SIZE).also(input::readFully)
        seal = mine.meet(other, isCaller, secret) ?: throw strange()
        thread(name = "parcel-pulse", isDaemon = true) { beat() }
        Unit
    }

    fun close(why: Trouble = Trouble.lost()) {
        synchronized(this) { if (trouble == null) trouble = why }
        runCatching { socket.close() }
    }

    private fun beat() {
        while (trouble == null) {
            Thread.sleep(1000)
            if (System.nanoTime() - saidAt < 2_000_000_000 || !lock.tryLock()) continue
            // Пока кто-то говорит, биение не нужно.
            try {
                say(Kind.BEAT)
                flush()
            } catch (_: IOException) {
                return
            } finally {
                lock.unlock()
            }
        }
    }

    /** Мелочь копится и уходит вместе: тысяча маленьких файлов идёт сплошным потоком. */
    fun say(kind: Kind, body: ByteArray = NOTHING, count: Int = body.size) = lock.withLock {
        words.write(kind.ordinal + 1)
        words.write(ByteBuffer.allocate(4).putInt(count).array())
        words.write(body, 0, count)
        if (words.size() >= PIECE) flush()
    }

    fun say(kind: Kind, body: String) = say(kind, body.toByteArray())

    fun flush() = lock.withLock {
        attempt {
            val all = words.toByteArray()
            words.reset()
            for (from in all.indices step Seal.MOST) {
                val record = seal.seal(all, from, minOf(Seal.MOST, all.size - from))
                output.writeInt(record.size)
                output.write(record)
            }
            output.flush()
            saidAt = System.nanoTime()
        }
    }

    /** Сказать последнее и дать ему дойти. */
    fun finish(kind: Kind, body: String) {
        runCatching {
            say(kind, body)
            flush()
            socket.shutdownOutput()
            // Закрыть сразу нельзя: непрочитанное биение той стороны стёрло бы и наше последнее слово.
            socket.soTimeout = 2000
            val rest = ByteArray(4096)
            while (input.read(rest) >= 0) Unit
        }
    }

    fun hear(): Pair<Kind, ByteArray> = attempt { message() }

    private fun message(): Pair<Kind, ByteArray> {
        while (true) {
            val head = ByteBuffer.wrap(take(5))
            val kind = Kind.entries.getOrNull(head.get() - 1)
            val size = head.getInt()
            if (kind == null || size !in 0..MOST) throw strange()
            val body = take(size)
            if (kind != Kind.BEAT) return kind to body
        }
    }

    private fun take(count: Int): ByteArray {
        val out = ByteArray(count)
        var done = 0
        while (done < count) {
            if (at == plain.size) next()
            val part = minOf(count - done, plain.size - at)
            plain.copyInto(out, done, at, at + part)
            at += part
            done += part
        }
        return out
    }

    private fun next() {
        val size = input.readInt()
        if (size !in Seal.TAG + 1..Seal.MOST + Seal.TAG) throw Trouble.lost()
        plain = seal.open(ByteArray(size).also(input::readFully))
        at = 0
    }

    /** Чем бы ни кончилось, причина у разговора одна — первая. */
    private inline fun <T> attempt(work: () -> T): T {
        trouble?.let { throw it }
        try {
            return work()
        } catch (error: Exception) {
            close(error as? Trouble ?: Trouble.lost())
            throw trouble!!
        }
    }

    private fun strange() = Trouble("Версии AxrTube на устройствах разные. Обновите обе", isFinal = true)

    companion object {
        const val PIECE = 512 * 1024
        private const val MOST = 64 shl 20
        private val NOTHING = ByteArray(0)
    }
}
