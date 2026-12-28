package app.axrtube.android.torrent

import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSourceException
import androidx.media3.datasource.DataSpec
import java.io.IOException

/** Недокачанный фильм глазами плеера. */
@OptIn(UnstableApi::class)
class TorrentSource(private val engine: TorrentEngine) : BaseDataSource(true) {
    private var film: TorrentFilm? = null
    private var place: Uri? = null
    private var at = 0L
    private var left = 0L

    override fun open(dataSpec: DataSpec): Long {
        transferInitializing(dataSpec)
        place = dataSpec.uri
        val film = attempt { TorrentFilm.open(engine, "${dataSpec.uri}") }.also { film = it }
        if (dataSpec.position > film.length) throw DataSourceException(PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE)
        at = dataSpec.position
        left = film.length - at
        if (dataSpec.length != C.LENGTH_UNSET.toLong()) left = minOf(left, dataSpec.length)
        transferStarted(dataSpec)
        return left
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (left == 0L) return C.RESULT_END_OF_INPUT
        val count = attempt { film!!.read(at, buffer, offset, minOf(left, length.toLong()).toInt()) }
        at += count
        left -= count
        bytesTransferred(count)
        return count
    }

    private fun <T> attempt(work: () -> T): T = try {
        work()
    } catch (error: IOException) {
        throw DataSourceException(error, PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED)
    }

    override fun getUri(): Uri? = place

    override fun close() {
        place = null
        val film = film ?: return
        this.film = null
        film.close()
        transferEnded()
    }
}
