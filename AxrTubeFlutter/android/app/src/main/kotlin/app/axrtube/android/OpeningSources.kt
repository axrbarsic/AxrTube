package app.axrtube.android

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.MergingMediaSource

/** Обычный источник, а для скачанного видео — два файла сразу: картинка и звук лежат отдельно. */
@OptIn(UnstableApi::class)
class OpeningSources(context: Context, private val usual: DefaultMediaSourceFactory = DefaultMediaSourceFactory(YouTubeData.factory(context))) :
    MediaSource.Factory by usual {
    override fun createMediaSource(mediaItem: MediaItem): MediaSource {
        val picture = usual.createMediaSource(mediaItem)
        val sound = mediaItem.requestMetadata.extras?.getString(YouTubeData.SOUND) ?: return picture
        val item = MediaItem.Builder().setMediaId(mediaItem.mediaId).setUri(sound).build()
        return MergingMediaSource(picture, usual.createMediaSource(item))
    }
}
