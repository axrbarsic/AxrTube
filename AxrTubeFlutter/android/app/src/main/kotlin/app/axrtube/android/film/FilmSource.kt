package app.axrtube.android.film

import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSourceException
import androidx.media3.datasource.DataSpec
import java.io.IOException
import java.io.InputStream
import java.net.InetSocketAddress
import java.net.Socket

/** Файл с телефона глазами плеера: `axrfilm://адрес:порт/ключ`. */
@OptIn(UnstableApi::class)
class FilmSource : BaseDataSource(true) {
    private var phone: Socket? = null
    private var input: InputStream? = null
    private var place: Uri? = null
    private var left = 0L
    private var isOpen = false

    override fun open(dataSpec: DataSpec): Long {
        transferInitializing(dataSpec)
        place = dataSpec.uri
        try {
            val phone = Socket().also { phone = it }
            phone.receiveBufferSize = 1 shl 20
            phone.connect(InetSocketAddress(dataSpec.uri.host!!, dataSpec.uri.port), PATIENCE)
            phone.soTimeout = PATIENCE
            phone.getOutputStream().write(FilmTalk.ask(dataSpec.uri.lastPathSegment.orEmpty(), dataSpec.position))
            val input = phone.getInputStream().also { input = it }
            val length = FilmTalk.length(input)
            if (length == FilmTalk.REFUSED) throw IOException("телефон не отдал файл")
            if (dataSpec.position > length) throw DataSourceException(PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE)
            left = length - dataSpec.position
            if (dataSpec.length != C.LENGTH_UNSET.toLong()) left = minOf(left, dataSpec.length)
        } catch (error: DataSourceException) {
            throw error
        } catch (error: IOException) {
            throw DataSourceException(error, PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED)
        }
        isOpen = true
        transferStarted(dataSpec)
        return left
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (left == 0L) return C.RESULT_END_OF_INPUT
        val count = try {
            input!!.read(buffer, offset, minOf(left, length.toLong()).toInt())
        } catch (error: IOException) {
            throw DataSourceException(error, PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED)
        }
        // Файл не кончился, а телефон замолчал: плеер спросит с этого же места ещё раз.
        if (count < 0) throw DataSourceException(PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED)
        left -= count
        bytesTransferred(count)
        return count
    }

    override fun getUri(): Uri? = place

    override fun close() {
        runCatching { phone?.close() }
        phone = null
        input = null
        place = null
        if (isOpen) transferEnded()
        isOpen = false
    }

    private companion object {
        const val PATIENCE = 12_000
    }
}
