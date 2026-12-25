package app.axrtube.android.streams

import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.cache.Cache
import androidx.media3.datasource.cache.CacheEvictor
import androidx.media3.datasource.cache.CacheSpan

/**
 * Освобождает место целыми роликами, начиная с давно просмотренных: половина ролика без сети бесполезна.
 * Играющий не трогает. Кэш зовёт его под своим замком, поэтому свой здесь не нужен.
 */
@OptIn(UnstableApi::class)
class VideoEvictor(private val onRemoved: (String) -> Unit = {}) : CacheEvictor {
    private class Entry(var bytes: Long = 0, var usedAt: Long = 0, val spans: MutableSet<CacheSpan> = mutableSetOf())

    private val videos = HashMap<String, Entry>()

    @Volatile var limit = StreamRoom.DEFAULT_LIMIT
    @Volatile var playing: String? = null

    /** Растёт с каждой переменой: по нему видно, что полоса скачанного устарела. */
    @Volatile var changes = 0
        private set

    fun bytes(video: String): Long = videos[video]?.bytes ?: 0

    override fun requiresCacheSpanTouches() = true

    override fun onCacheInitialized() = Unit

    override fun onStartFile(cache: Cache, key: String, position: Long, length: Long) =
        trim(cache, coming = maxOf(length, 0), writing = StreamKeys.videoOf(key))

    fun trim(cache: Cache, coming: Long = 0, writing: String? = null) {
        val old = videos.entries.filter { it.key != playing && it.key != writing }.sortedBy { it.value.usedAt }.map { it.key }
        for (video in old) {
            if (videos.values.sumOf { it.bytes } + coming <= limit) return
            videos[video]?.spans?.toList()?.forEach(cache::removeSpan)
            videos.remove(video)
            onRemoved(video)
        }
    }

    override fun onSpanAdded(cache: Cache, span: CacheSpan) {
        val entry = videos.getOrPut(StreamKeys.videoOf(span.key), ::Entry)
        if (entry.spans.add(span)) entry.bytes += span.length
        entry.usedAt = maxOf(entry.usedAt, span.lastTouchTimestamp)
        changes++
    }

    override fun onSpanRemoved(cache: Cache, span: CacheSpan) {
        val entry = videos[StreamKeys.videoOf(span.key)] ?: return
        if (entry.spans.remove(span)) entry.bytes -= span.length
        changes++
    }

    override fun onSpanTouched(cache: Cache, oldSpan: CacheSpan, newSpan: CacheSpan) {
        onSpanRemoved(cache, oldSpan)
        onSpanAdded(cache, newSpan)
    }
}
