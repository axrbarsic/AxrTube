package app.axrtube.android.parcel

import org.json.JSONObject
import java.io.Closeable
import java.io.DataInputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * Одна дорога по Bluetooth, на обоих концах одинаковая (`AirTalk.swift`). Сначала стороны называют себя, потом дорога ждёт.
 * Звонящий говорит «C», ему отвечают «K», и дальше идут байты обычного зашифрованного разговора. До звонка можно обменяться записками ([Shortcut]). Кончился — кончилась и дорога.
 */
class AirTalk(input: InputStream, private val output: OutputStream, private val road: Closeable) {
    private val input = DataInputStream(input)
    private var secret: Secret? = null
    private var answer: CompletableFuture<Boolean>? = null

    /** Кто на том конце; `null` — чужой. */
    fun meet(me: String, name: String, secret: Secret): Peer? {
        this.secret = secret
        val card = JSONObject(mapOf("id" to me, "name" to name, "tag" to secret.tag(me))).toString().toByteArray()
        output.write(byteArrayOf((card.size shr 8).toByte(), card.size.toByte()) + card)
        output.flush()
        val size = input.readUnsignedShort()
        if (size > 1024) return null
        val other = JSONObject(String(ByteArray(size).also(input::readFully)))
        val id = other.getString("id")
        return if (other.getString("tag") == secret.tag(id)) Peer(id, other.getString("name"), emptyList(), 0) else null
    }

    /** Ждёт звонка, нашего или к нам, и проводит разговор до конца. [port] — дверь, в которую стучат по сети. */
    fun serve(port: Int, onNote: (word: Char, text: String) -> Unit = { _, _ -> }) {
        while (true) {
            when (val word = input.read()) {
                in NOTES -> {
                    val text = secret!!.unwrap(ByteArray(input.readUnsignedShort()).also(input::readFully))
                    onNote(word.toChar(), text)
                }
                WELCOME -> return synchronized(this) { answer }?.takeIf { it.complete(true) }?.let { move(near) } ?: Unit
                CALL -> {
                    // Позвали друг друга разом: та сторона уступит.
                    if (synchronized(this) { answer } != null) continue
                    synchronized(this) { answer = CompletableFuture.completedFuture(false) }
                    say(WELCOME)
                    return move(Socket(HERE, port))
                }
                else -> return
            }
        }
    }

    private lateinit var near: Socket

    /** `false` — дорога занята разговором. */
    fun tell(word: Char, text: String): Boolean = synchronized(this) {
        if (answer != null) return false
        val note = secret!!.wrap(text)
        runCatching {
            output.write(byteArrayOf(word.code.toByte(), (note.size shr 8).toByte(), note.size.toByte()) + note)
            output.flush()
        }.isSuccess
    }

    /** Пустить по дороге наш разговор: байты этого соединения уйдут по Bluetooth. `null` — занята или оборвалась. */
    fun call(): Socket? {
        val wish = CompletableFuture<Boolean>()
        synchronized(this) {
            if (answer != null) return null
            answer = wish
        }
        val far = ServerSocket(0, 1, HERE).use { door ->
            val far = Socket(HERE, door.localPort)
            near = door.accept()
            far
        }
        try {
            say(CALL)
            if (wish.get(8, TimeUnit.SECONDS)) return far
        } catch (_: Exception) {
            // Дорогу с безответным звонком закрываем: новую положат сразу.
        }
        far.close()
        near.close()
        close()
        return null
    }

    fun close() {
        synchronized(this) { answer }?.complete(false)
        runCatching { road.close() }
    }

    private fun say(word: Int) {
        output.write(word)
        output.flush()
    }

    private fun move(link: Socket) {
        link.tcpNoDelay = true
        val away = thread(name = "parcel-air", isDaemon = true) {
            runCatching { pour(link.getInputStream(), output) }
            // Bluetooth ещё везёт последние слова, а закрытие их бы стёрло.
            runCatching { Thread.sleep(1500) }
            runCatching { road.close() }
        }
        try {
            pour(input, link.getOutputStream())
        } catch (_: IOException) {
            // Обрыв разговор заметит сам.
        }
        runCatching { link.shutdownOutput() }
        away.join(3000)
        runCatching { link.close() }
    }

    private fun pour(from: InputStream, to: OutputStream) {
        val piece = ByteArray(1 shl 14)
        while (true) {
            val count = from.read(piece)
            if (count < 0) return
            to.write(piece, 0, count)
            to.flush()
        }
    }

    private companion object {
        val NOTES = "nNJX".map { it.code }
        const val CALL = 'C'.code
        const val WELCOME = 'K'.code
        val HERE: InetAddress = InetAddress.getByName("127.0.0.1")
    }
}
