package app.axrtube.android.torrent

import app.axrtube.android.film.FilmReader
import org.libtorrent4j.TorrentHandle
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile

/**
 * Файл, который ещё качается. Читать можно с любого места: нужные куски библиотека качает первыми, а мы их ждём.
 * Перемотали — срочным становится новое место.
 */
class TorrentFilm(private val torrent: TorrentHandle, private val index: Int, folder: String) : FilmReader {
    private val about = torrent.torrentFile()
    private val piece = about.pieceLength().toLong()
    private val start = about.files().fileOffset(index)
    private val place = File(about.files().filePath(index, folder))
    private val last = about.files().lastPieceIndexAtFile(index)
    private val window = maxOf(LEAST, (AHEAD / piece).toInt())
    private var file: RandomAccessFile? = null
    private var ready = -1
    @Volatile private var isClosed = false

    override val length: Long = about.files().fileSize(index)

    override fun read(at: Long, into: ByteArray, offset: Int, count: Int): Int {
        if (at >= length) return -1
        val from = start + at
        val number = (from / piece).toInt()
        if (number != ready) await(number)
        // За концом куска может быть ещё пусто.
        val most = minOf(count.toLong(), length - at, (number + 1) * piece - from).toInt()
        val file = file ?: RandomAccessFile(place, "r").also { file = it }
        file.seek(at)
        return file.read(into, offset, most).also { if (it < 0) throw IOException("файл короче, чем обещала раздача") }
    }

    private fun await(number: Int) {
        if (number != ready + 1) {
            // Перемотали: прежнее место больше не срочное, дальше качать подряд отсюда.
            torrent.clearPieceDeadlines()
            torrent.setSequentialRange(number)
        }
        hurry(number)
        val end = System.nanoTime() + PATIENCE
        var turns = 0
        while (!torrent.havePiece(number)) {
            if (isClosed) throw IOException("чтение закончено")
            if (!torrent.isValid) throw IOException("раздачу убрали")
            if (System.nanoTime() > end) throw IOException("кусок фильма ещё не скачался")
            Thread.sleep(STEP)
            // Другой читатель мог перетянуть срочность на себя.
            if (++turns % 20 == 0) hurry(number)
        }
        ready = number
    }

    private fun hurry(number: Int) {
        for (step in 0 until window) {
            val next = number + step
            if (next > last) return
            if (!torrent.havePiece(next)) torrent.setPieceDeadline(next, step * PACE)
        }
    }

    override fun close() {
        isClosed = true
        runCatching { file?.close() }
    }

    companion object {
        const val SCHEME = "torrent"
        private const val LEAST = 4
        private const val AHEAD = 24L shl 20
        private const val PACE = 300
        private const val STEP = 50L
        private const val PATIENCE = 60_000_000_000L

        /** Адрес вида `torrent:раздача/номер файла`. */
        fun parts(address: String): Pair<String, Int>? {
            val (id, index) = address.substringAfter(':').split('/').takeIf { it.size == 2 } ?: return null
            return (index.toIntOrNull() ?: return null).let { if (id.matches(ID) && it >= 0) id to it else null }
        }

        fun open(engine: TorrentEngine, address: String): TorrentFilm {
            val (id, index) = parts(address) ?: throw IOException("неверный адрес раздачи")
            val torrent = engine.find(id) ?: throw IOException("этой раздачи больше нет")
            if (!torrent.status().hasMetadata()) throw IOException("раздача ещё не отвечает")
            if (index >= torrent.torrentFile().numFiles()) throw IOException("в раздаче нет такого файла")
            return TorrentFilm(torrent, index, engine.folder(torrent))
        }

        private val ID = Regex("[0-9a-f]{40}")
    }
}
