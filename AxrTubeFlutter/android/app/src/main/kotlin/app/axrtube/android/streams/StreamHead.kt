package app.axrtube.android.streams

import android.content.Context
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.StreamKey
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.hls.offline.HlsDownloader
import androidx.media3.exoplayer.hls.playlist.HlsMultivariantPlaylist
import androidx.media3.exoplayer.hls.playlist.HlsPlaylistParser
import androidx.media3.exoplayer.offline.Downloader
import androidx.media3.exoplayer.offline.ProgressiveDownloader
import androidx.media3.exoplayer.upstream.ParsingLoadable
import app.axrtube.android.YouTubeData
import java.util.concurrent.Executor

/** «Загружать следующее видео»: заранее качает первую минуту, чтобы ролик начался сразу. */
@OptIn(UnstableApi::class)
class StreamHead(private val context: Context) {
    @Volatile private var work: Downloader? = null

    fun cancel() {
        work?.cancel()
        work = null
    }

    /** Зовётся не с главного потока и возвращается, когда минута скачана. */
    fun load(id: String, address: String, agent: String, isHls: Boolean, height: Int) {
        val cache = StreamCache.of(context)
        cache.measure()
        if (!cache.hasRoom(StreamKeys.video(id))) return
        // Свой User-Agent: у следующего ролика он может быть другим, а играющему нужен прежний.
        val network = YouTubeData.factory(context) { agent }
        val item = MediaItem.Builder().setUri(address)
        val work = if (isHls) {
            val list = ParsingLoadable.load(
                cache.lists(network).createDataSource(), HlsPlaylistParser(), Uri.parse(address), C.DATA_TYPE_MANIFEST,
            ) as? HlsMultivariantPlaylist ?: return
            HlsDownloader.Factory(cache.source(StreamCache.SEGMENT, network = network)).setExecutor(Executor(Runnable::run))
                .setDurationUs(SECONDS * C.MICROS_PER_SECOND).create(item.setStreamKeys(tracks(list, height)).build())
        } else {
            val source = cache.source(StreamCache.SOUND, network = network)
            ProgressiveDownloader(item.setCustomCacheKey(StreamKeys.file(id, address)).build(), source, Executor(Runnable::run), 0, SOUND_BYTES)
        }
        this.work = work
        work.download(null)
        this.work = null
    }

    private fun tracks(list: HlsMultivariantPlaylist, height: Int): List<StreamKey> {
        val fitting = list.variants.withIndex().filter { it.value.format.height in 1..height }
        val picture = fitting.maxWithOrNull(compareBy({ it.value.format.height }, { it.value.format.bitrate }))
            ?: list.variants.withIndex().minByOrNull { it.value.format.bitrate } ?: return emptyList()
        val group = list.audios.withIndex().filter { it.value.url != null && it.value.groupId == picture.value.audioGroupId }
        val sound = group.firstOrNull { it.value.format.selectionFlags and C.SELECTION_FLAG_DEFAULT != 0 } ?: group.firstOrNull()
        return listOfNotNull(
            StreamKey(HlsMultivariantPlaylist.GROUP_INDEX_VARIANT, picture.index),
            sound?.let { StreamKey(HlsMultivariantPlaylist.GROUP_INDEX_AUDIO, it.index) },
        )
    }

    private companion object {
        const val SECONDS = 60L

        /** Минута самого тяжёлого звука. */
        const val SOUND_BYTES = 1024L * 1024
    }
}
