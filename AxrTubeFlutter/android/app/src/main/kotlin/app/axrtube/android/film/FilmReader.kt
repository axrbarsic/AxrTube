package app.axrtube.android.film

import android.content.Context
import android.net.Uri
import app.axrtube.android.torrent.TorrentEngine
import app.axrtube.android.torrent.TorrentFilm
import java.io.Closeable
import java.io.FileInputStream
import java.io.IOException
import java.nio.ByteBuffer

/** Файл фильма, который читают с любого места. Читает один поток, закрыть можно из другого. */
interface FilmReader : Closeable {
    val length: Long

    /** Сколько прочитано, `-1` — конец. Недокачанного куска ждёт. */
    fun read(at: Long, into: ByteArray, offset: Int, count: Int): Int

    companion object {
        fun open(context: Context, film: Uri): FilmReader =
            if (film.scheme == TorrentFilm.SCHEME) TorrentFilm.open(TorrentEngine.of(context), "$film")
            else FileFilm(context.contentResolver.openAssetFileDescriptor(film, "r")?.createInputStream() ?: throw IOException("файла нет"))
    }
}

/** Файл, который лежит на телефоне целиком. */
class FileFilm(private val file: FileInputStream) : FilmReader {
    override val length: Long = file.channel.size()

    override fun read(at: Long, into: ByteArray, offset: Int, count: Int): Int =
        file.channel.position(at).read(ByteBuffer.wrap(into, offset, count))

    override fun close() = file.close()
}
