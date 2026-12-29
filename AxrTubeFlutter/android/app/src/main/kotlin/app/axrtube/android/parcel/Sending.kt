package app.axrtube.android.parcel

import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.LinkedBlockingQueue
import kotlin.concurrent.thread

/**
 * Отправка одной посылки. Что уже дошло, говорит принимающий, поэтому после обрыва всё просто повторяется с начала
 * разговора, а не с начала посылки.
 */
class Sending(private val line: Line, private val me: Hello, private val source: Source) {
    /** Ждём, пока на том устройстве разрешат. */
    var onWait: () -> Unit = {}
    var onPass: (String) -> Unit = {}
    var onProgress: (Long) -> Unit = {}

    /** Пустой список просьб — всё дошло. */
    private sealed interface Answer {
        class Asks(val needs: List<Need>) : Answer
        class Over(val trouble: Trouble?) : Answer
    }

    private val answers = LinkedBlockingQueue<Answer>()

    fun run() {
        line.open()
        line.say(Kind.HELLO, Words.of(me))
        line.say(Kind.OFFER, Words.of(source.cargo))
        line.flush()
        thread(name = "parcel-ear", isDaemon = true) { listen() }
        repeat(ROUNDS) {
            when (val answer = answers.take()) {
                is Answer.Over -> return answer.trouble?.let { throw it } ?: onProgress(source.cargo.size)
                is Answer.Asks -> {
                    answer.needs.forEach(::send)
                    line.say(Kind.ALL)
                    line.flush()
                }
            }
        }
        val last = answers.take()
        if (last !is Answer.Over) throw Trouble("Файлы меняются на ходу. Повторите, когда их перестанут трогать")
        last.trouble?.let { throw it }
        onProgress(source.cargo.size)
    }

    private fun listen() {
        try {
            while (true) {
                val (kind, body) = line.hear()
                when (kind) {
                    Kind.WAIT -> onWait()
                    Kind.HELLO -> onPass(Words.read(body) { it.getString("pass") })
                    Kind.GOT -> onProgress(Words.read(body) { it.getLong("bytes") })
                    Kind.NEED -> answers += Answer.Asks(Words.needs(body))
                    Kind.FINISHED -> {
                        answers += Answer.Over(null)
                        return
                    }
                    Kind.FAIL -> throw Words.read(body) { Trouble(it.getString("text"), it.getBoolean("isFinal")) }
                    else -> throw Words.strange()
                }
            }
        } catch (error: Exception) {
            val why = error as? Trouble ?: Trouble.lost()
            answers += Answer.Over(why)
            line.close(why)
        }
    }

    private fun send(need: Need) {
        val item = source.cargo.items.getOrNull(need.index) ?: throw Trouble.lost()
        // Начало могло быть от прежнего содержимого: сверяем, прежде чем дописывать.
        val mine = if (need.from in 1..item.size) begin(item, need.from)?.takeIf { it.second == need.print } else null
        val from = if (mine == null) 0 else need.from
        val print = mine?.first ?: sha256()
        val file = try {
            source.open(item, from)
        } catch (_: IOException) {
            throw changed()
        }
        file.use {
            line.say(Kind.FILE, Words.start(need.index, from))
            val packing = Packing(item)
            val piece = ByteArray(Line.PIECE)
            var left = item.size - from
            while (left > 0) {
                val count = read(it, piece, minOf(left, piece.size.toLong()).toInt())
                print.update(piece, 0, count)
                left -= count
                val small = packing.pack(piece, count)
                if (small == null) line.say(Kind.DATA, piece, count) else line.say(Kind.PACKED, small)
            }
            line.say(Kind.END, print.digest().hex())
        }
    }

    private fun begin(item: Item, end: Long) = try {
        val print = source.open(item, 0).use { Inbox.print(it, end) }
        print to (print.clone() as java.security.MessageDigest).digest().hex()
    } catch (_: IOException) {
        null
    }

    private fun read(file: java.io.InputStream, piece: ByteArray, most: Int): Int {
        var done = 0
        try {
            while (done < most) {
                val count = file.read(piece, done, most - done)
                if (count < 0) throw changed()
                done += count
            }
        } catch (error: IOException) {
            throw error as? Trouble ?: changed()
        }
        return done
    }

    /** Следующая попытка составит список заново. */
    private fun changed() = Trouble("Файл изменился или пропал, пока шла передача")

    private companion object {
        const val ROUNDS = 4
    }
}
