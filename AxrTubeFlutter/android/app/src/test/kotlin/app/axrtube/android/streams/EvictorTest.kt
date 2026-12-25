package app.axrtube.android.streams

import androidx.media3.datasource.cache.Cache
import androidx.media3.datasource.cache.CacheSpan
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File
import java.lang.reflect.Proxy

class EvictorTest {
    private val gone = mutableListOf<String>()
    private val evictor = VideoEvictor { gone += it }

    /** Кэш без диска: умеет только удалять кусок и говорить об этом. */
    private val cache: Cache = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(Cache::class.java)) { self, method, values ->
        if (method.name == "removeSpan") evictor.onSpanRemoved(self as Cache, values[0] as CacheSpan)
        null
    } as Cache

    private fun add(key: String, usedAt: Long) = evictor.onSpanAdded(cache, CacheSpan(key, 0, 100, usedAt, File("$key-$usedAt")))

    @Test fun oldestVideoLeavesWholeAndPlayingOneStays() {
        add("a/1/0/0", 1)
        add("b/1/0/0", 2)
        add("b/1/0/1", 9)
        add("c/1/0/0", 5)
        evictor.playing = "a"
        evictor.limit = 400
        evictor.onStartFile(cache, "a/1/0/1", 0, 100)
        assertEquals(listOf("c"), gone)
        assertEquals(200, evictor.bytes("b"))
        evictor.limit = 0
        evictor.trim(cache)
        assertEquals(listOf("c", "b"), gone)
        assertEquals(100, evictor.bytes("a"))
    }
}
