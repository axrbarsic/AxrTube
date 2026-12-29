package app.axrtube.android

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.MergingMediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import app.axrtube.android.film.FilmExtractors
import app.axrtube.android.film.FilmSource
import app.axrtube.android.film.FilmTalk
import app.axrtube.android.film.LocalFilm
import app.axrtube.android.film.SiteFilm
import app.axrtube.android.streams.StreamCache
import app.axrtube.android.streams.StreamKeys
import app.axrtube.android.torrent.TorrentEngine
import app.axrtube.android.torrent.TorrentFilm
import app.axrtube.android.torrent.TorrentSource

/**
 * Откуда играет ролик: запись идёт через кэш просмотра, эфир и файлы с телефона напрямую.
 * У скачанного видео файлов два: картинка и звук лежат отдельно.
 */
@OptIn(UnstableApi::class)
class OpeningSources(
    private val context: Context,
    private val usual: DefaultMediaSourceFactory = DefaultMediaSourceFactory(YouTubeData.factory(context)),
) : MediaSource.Factory by usual {
    override fun createMediaSource(mediaItem: MediaItem): MediaSource {
        val extras = mediaItem.requestMetadata.extras
        if (extras?.getBoolean(YouTubeData.KEEP) == true) return kept(mediaItem)
        // Фильм с телефона: адреса YouTube и кэш просмотра тут ни при чём.
        if (mediaItem.localConfiguration?.uri?.scheme == FilmTalk.SCHEME) {
            return ProgressiveMediaSource.Factory({ FilmSource() }, FilmExtractors).createMediaSource(mediaItem)
        }
        if (mediaItem.localConfiguration?.uri?.scheme == TorrentFilm.SCHEME) {
            val engine = TorrentEngine.of(context)
            return ProgressiveMediaSource.Factory({ TorrentSource(engine) }, FilmExtractors).createMediaSource(mediaItem)
        }
        SiteFilm.of(context, mediaItem)?.let { return it }
        // Раздача на самом телевизоре: движок рядом, он отдаёт фильм с любого места.
        LocalFilm.of(mediaItem)?.let { return it }
        val picture = usual.createMediaSource(mediaItem)
        val sound = extras?.getString(YouTubeData.SOUND) ?: return picture
        val item = MediaItem.Builder().setMediaId(mediaItem.mediaId).setUri(sound).build()
        return MergingMediaSource(picture, usual.createMediaSource(item))
    }

    private fun kept(item: MediaItem): MediaSource {
        val cache = StreamCache.of(context)
        val video = StreamKeys.video(item.mediaId)
        cache.play(video)
        cache.measure()
        val hasRoom = cache.hasRoom(video)
        return if (item.localConfiguration?.mimeType == MimeTypes.APPLICATION_M3U8) {
            HlsMediaSource.Factory(cache.hls(hasRoom)).createMediaSource(item)
        } else {
            ProgressiveMediaSource.Factory(cache.source(StreamCache.SOUND, hasRoom)).createMediaSource(item)
        }
    }

    companion object {
        /** Адрес доходит до службы только в `requestMetadata`, плееру он нужен на своём месте. */
        fun readable(item: MediaItem): MediaItem {
            val address = item.requestMetadata.mediaUri
            val mime = item.requestMetadata.extras?.getString(YouTubeData.MIME)
            val isKept = item.requestMetadata.extras?.getBoolean(YouTubeData.KEEP) == true
            return item.buildUpon().setUri(address).setMimeType(mime)
                .setCustomCacheKey(if (isKept && mime == null) StreamKeys.file(item.mediaId, "$address") else null).build()
        }
    }
}
