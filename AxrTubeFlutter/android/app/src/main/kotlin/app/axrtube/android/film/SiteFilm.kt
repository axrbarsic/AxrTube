package app.axrtube.android.film

import android.content.Context
import android.os.Bundle
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource

/** Видео с чужого сайта: просим его теми же словами, что и браузер, иначе сайт его не отдаст. */
@OptIn(UnstableApi::class)
object SiteFilm {
    const val HEADERS = "headers"
    private const val COOKIE = "Cookie"
    private const val PATIENCE = 15_000

    fun pack(headers: Map<String, String>) = Bundle().apply { headers.forEach { (name, value) -> putString(name, value) } }

    /** `null`, если это не оно. */
    fun of(context: Context, item: MediaItem): MediaSource? {
        val packed = item.requestMetadata.extras?.getBundle(HEADERS) ?: return null
        val headers = packed.keySet().mapNotNull { name -> packed.getString(name)?.let { name to it } }.toMap()
        val home = item.localConfiguration?.uri?.host
        val road = DefaultHttpDataSource.Factory().setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(PATIENCE).setReadTimeoutMs(PATIENCE).setUserAgent(headers["User-Agent"])
        val source = ResolvingDataSource.Factory(road) { it.withAdditionalHeaders(wordsFor(it.uri.host, home, headers)) }
        return DefaultMediaSourceFactory(DefaultDataSource.Factory(context, source), FilmExtractors).createMediaSource(item)
    }

    /** Вход на сайт слышит только сам этот сайт: куски видео часто лежат на чужих. */
    fun wordsFor(host: String?, home: String?, headers: Map<String, String>) =
        if (host == home) headers else headers - COOKIE
}
