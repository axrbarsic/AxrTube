package app.axrtube.android

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Process
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.TeeAudioProcessor
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/** Плеер живёт в службе: экран можно погасить или закрыть, а звук и кнопки на блокировке остаются. */
@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val player = ExoPlayer.Builder(this, SoundTapRenderers(this))
            .setMediaSourceFactory(DefaultMediaSourceFactory(YouTubeData.factory(this)))
            // Второй аргумент: уступать звонкам и навигатору.
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), true,
            )
            .setHandleAudioBecomingNoisy(true)
            // Без этого при погашенном экране телефон усыпляет сеть, и звук обрывается.
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()
        player.addListener(SoundPlace)
        SoundTap.heard = { player.currentPosition }
        // Нажатие на плеер в шторке возвращает в приложение.
        val screen = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        session = MediaSession.Builder(this, QueuePlayer(player)).setCallback(Opening).setSessionActivity(screen).build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) = session

    override fun onDestroy() {
        SoundTap.heard = null
        session?.run {
            player.release()
            release()
        }
        session = null
        super.onDestroy()
    }

    /** Адрес ролика доходит до службы только в `requestMetadata`, поэтому собираем запись заново. */
    private object Opening : MediaSession.Callback {
        override fun onAddMediaItems(
            mediaSession: MediaSession,
            controller: MediaSession.ControllerInfo,
            mediaItems: MutableList<MediaItem>,
        ): ListenableFuture<MutableList<MediaItem>> {
            // Чужим приложениям открывать здесь свои адреса незачем.
            if (controller.uid != Process.myUid()) {
                return Futures.immediateFuture(mutableListOf())
            }
            val items = mediaItems.map { item ->
                item.requestMetadata.extras?.getString(YouTubeData.AGENT)?.let { YouTubeData.agent = it }
                item.buildUpon().setUri(item.requestMetadata.mediaUri).setMimeType(
                    item.requestMetadata.extras?.getString(YouTubeData.MIME),
                ).build()
            }
            return Futures.immediateFuture(items.toMutableList())
        }
    }

    /** Место в ролике, с которого [SoundTap] заново отсчитывает звук. */
    private object SoundPlace : Player.Listener {
        override fun onPositionDiscontinuity(old: Player.PositionInfo, new: Player.PositionInfo, reason: Int) {
            SoundTap.startMs = new.positionMs
        }

        override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
            SoundTap.startMs = 0
        }
    }

    /** Обычный вывод звука, только копия отсчётов уходит в [SoundTap]. */
    private class SoundTapRenderers(context: Context) : DefaultRenderersFactory(context) {
        override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioTrackPlaybackParams: Boolean): AudioSink =
            DefaultAudioSink.Builder(context).setAudioProcessors(arrayOf(TeeAudioProcessor(SoundTap))).build()
    }
}
