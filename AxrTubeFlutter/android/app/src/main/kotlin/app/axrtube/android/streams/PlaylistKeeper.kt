package app.axrtube.android.streams

import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSourceUtil
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.TransferListener
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException

/**
 * Списки кусков всегда берутся из сети: в них подписанные адреса. Копия на диске нужна,
 * чтобы скачанный ролик открылся без сети.
 */
@OptIn(UnstableApi::class)
class PlaylistKeeper(private val network: DataSource, private val folder: File, private val bytes: (String) -> Long) : DataSource {
    private var body: ByteArrayInputStream? = null
    private var address: Uri? = null

    override fun addTransferListener(listener: TransferListener) = network.addTransferListener(listener)

    override fun open(spec: DataSpec): Long {
        val key = StreamKeys.playlist("${spec.uri}")
        val file = key?.let { file(folder, it) }
        val data = try {
            network.open(spec)
            DataSourceUtil.readToEnd(network).also { found ->
                address = network.uri
                if (file != null) runCatching { keep(file, found) }
            }
        } catch (error: IOException) {
            val kept = file?.takeIf(File::exists)?.readBytes() ?: throw error
            address = spec.uri
            if (key.endsWith("/master")) MasterText.keptOnly(kept.decodeToString(), ::keptBytes).encodeToByteArray() else kept
        } finally {
            DataSourceUtil.closeQuietly(network)
        }
        body = ByteArrayInputStream(data)
        return data.size.toLong()
    }

    private fun keptBytes(playlist: String): Long {
        val key = StreamKeys.playlist(playlist) ?: return 0
        return if (file(folder, key).exists()) bytes(key) else 0
    }

    /** Недописанный список хуже отсутствующего, поэтому сначала рядом, потом на место. */
    private fun keep(file: File, data: ByteArray) {
        file.parentFile?.mkdirs()
        val draft = File.createTempFile("list", null, file.parentFile)
        draft.writeBytes(data)
        if (!draft.renameTo(file)) draft.delete()
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        val count = body?.read(buffer, offset, length) ?: -1
        return if (count < 0) C.RESULT_END_OF_INPUT else count
    }

    override fun getUri() = address

    override fun close() {
        body = null
        address = null
    }

    companion object {
        fun file(folder: File, key: String) = File(File(folder, StreamKeys.videoOf(key)), key.substringAfter('/').replace('/', '-'))
    }
}
