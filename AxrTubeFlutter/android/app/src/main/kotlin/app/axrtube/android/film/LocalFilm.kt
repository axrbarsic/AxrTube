package app.axrtube.android.film

import android.util.Base64
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource

/** Фильм из движка торрентов на этом же устройстве: `http://имя:пароль@127.0.0.1:порт/…`. */
@OptIn(UnstableApi::class)
object LocalFilm {
    private const val HERE = "127.0.0.1"

    /** Движок отвечает, только когда скачает нужный кусок. */
    private const val PATIENCE = 60_000

    /** `null`, если это не он. */
    fun of(item: MediaItem): MediaSource? {
        val link = item.localConfiguration?.uri ?: return null
        val pass = link.userInfo ?: return null
        if (link.host != HERE) return null
        val plain = link.buildUpon().encodedAuthority("$HERE:${link.port}").build()
        val header = "Basic " + Base64.encodeToString(pass.toByteArray(), Base64.NO_WRAP)
        val source = DefaultHttpDataSource.Factory().setConnectTimeoutMs(PATIENCE).setReadTimeoutMs(PATIENCE)
            .setDefaultRequestProperties(mapOf("Authorization" to header))
        return ProgressiveMediaSource.Factory(source, FilmExtractors).createMediaSource(item.buildUpon().setUri(plain).build())
    }
}
