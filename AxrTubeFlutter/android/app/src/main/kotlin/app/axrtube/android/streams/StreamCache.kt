package app.axrtube.android.streams

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.cache.CacheDataSink
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.CacheKeyFactory
import androidx.media3.datasource.cache.ContentMetadata
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.exoplayer.hls.HlsDataSourceFactory
import app.axrtube.android.YouTubeData
import java.io.File

/** Кэш просмотра: то, что уже прозвучало и показалось, второй раз не качается и играет без сети. */
@OptIn(UnstableApi::class)
class StreamCache private constructor(context: Context) {
    private val home = context.cacheDir
    private val lists = File(home, "stream-lists")
    private val evictor = VideoEvictor { File(lists, it).deleteRecursively() }
    private val store = SimpleCache(File(home, "streams"), evictor, StandaloneDatabaseProvider(context))
    private val network = YouTubeData.factory(context)
    private val keys = CacheKeyFactory { spec -> spec.key ?: StreamKeys.segment("${spec.uri}") ?: listKey("${spec.uri}") }

    @Volatile var ceiling = StreamRoom.DEFAULT_LIMIT
        set(value) {
            field = value
            measure()
        }

    val changes get() = evictor.changes
    val size get() = store.cacheSpace

    /** Места хватает, чтобы докачивать играющий ролик дальше. */
    fun hasRoom(video: String) = evictor.limit > LEAST_ROOM && synchronized(store) { evictor.bytes(video) } < evictor.limit

    fun has(video: String) = synchronized(store) { evictor.bytes(video) } > 0

    /** Метка «скачан целиком» лежит со списками ролика и исчезает вместе с ним. */
    private fun wholeMark(video: String, isSound: Boolean) = File(File(lists, video), if (isSound) "whole-sound" else "whole")

    fun markWhole(video: String, isSound: Boolean) {
        val mark = wholeMark(video, isSound)
        mark.parentFile?.mkdirs()
        mark.createNewFile()
    }

    fun isWholeVideo(video: String, isSound: Boolean) = has(video) && wholeMark(video, isSound).exists()

    /** Предел зависит от свободного места, а оно меняется. */
    fun measure() {
        evictor.limit = StreamRoom.limit(home.usableSpace, store.cacheSpace, ceiling)
        synchronized(store) { evictor.trim(store) }
    }

    fun play(video: String?) {
        evictor.playing = video
    }

    fun clear() {
        store.keys.toList().forEach(store::removeResource)
        lists.deleteRecursively()
    }

    /** Длина файла в байтах; отрицательная, если ещё неизвестна. */
    fun length(key: String) = ContentMetadata.getContentLength(store.getContentMetadata(key))

    /** Кусок скачан целиком. */
    fun isWhole(key: String): Boolean {
        val length = length(key)
        return length > 0 && store.isCached(key, 0, length)
    }

    /** Скачанные части файла долями его длины. */
    fun parts(key: String): List<Pair<Double, Double>> {
        val length = length(key).toDouble()
        if (length <= 0) return emptyList()
        return store.getCachedSpans(key).map { it.position / length to (it.position + it.length) / length }
    }

    /**
     * Кусок длиной [fragment] становится виден плееру, как только записан. У звука одним файлом
     * они мелкие: плеер не должен ждать, пока докачается всё.
     */
    fun source(fragment: Long, isWriting: Boolean = true, network: DataSource.Factory = this.network): CacheDataSource.Factory {
        val sink = CacheDataSink.Factory().setCache(store).setFragmentSize(fragment)
        return CacheDataSource.Factory().setCache(store).setCacheKeyFactory(keys).setUpstreamDataSourceFactory(lists(network))
            .setCacheWriteDataSinkFactory(if (isWriting) sink else null)
            // Кусок, который уже качается, плеер подождёт, а не возьмёт из сети второй раз.
            .setFlags(CacheDataSource.FLAG_BLOCK_ON_CACHE or CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
    }

    /** Плеер: списки всегда свежие, сами куски через кэш. */
    fun hls(isWriting: Boolean): HlsDataSourceFactory {
        val fresh = lists(network)
        val pieces = source(SEGMENT, isWriting)
        return HlsDataSourceFactory { type -> if (type == C.DATA_TYPE_MANIFEST) fresh.createDataSource() else pieces.createDataSource() }
    }

    fun lists(network: DataSource.Factory) = DataSource.Factory { PlaylistKeeper(network.createDataSource(), lists, ::trackBytes) }

    /** Сколько скачано от дорожки: её куски называются «ролик/дорожка/версия/номер». */
    private fun trackBytes(track: String) = store.keys.filter { it.startsWith("$track/") }.sumOf { store.getCachedBytes(it, 0, C.LENGTH_UNSET.toLong()) }

    /** Список, скачанный для докачки, живёт вместе со своим роликом, но под адресом этой сессии. */
    private fun listKey(address: String) =
        "${StreamKeys.playlist(address)?.let(StreamKeys::videoOf) ?: "other"}/list/${address.hashCode().toUInt().toString(16)}-${address.length}"

    companion object {
        private const val LEAST_ROOM = 16L * 1024 * 1024
        const val SEGMENT = 2L * 1024 * 1024
        const val SOUND = 512L * 1024

        @Volatile private var shared: StreamCache? = null

        /** Папку может держать только один кэш на всё приложение. */
        fun of(context: Context): StreamCache =
            shared ?: synchronized(this) { shared ?: StreamCache(context.applicationContext).also { shared = it } }
    }
}
