package app.axrtube.android

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import androidx.annotation.OptIn
import androidx.core.app.ServiceCompat
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.audio.TeeAudioProcessor
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import app.axrtube.android.dub.Dubber
import app.axrtube.android.streams.StreamFill
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import java.nio.ByteBuffer

/** Плеер живёт в службе: экран можно погасить или свернуть приложение, а звук и кнопки на блокировке остаются. */
@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null
    private var fill: StreamFill? = null
    private val clock = Handler(Looper.getMainLooper())

    override fun onCreate() {
        super.onCreate()
        running = this
    }

    private fun open(): MediaSession {
        clock.removeCallbacks(watch)
        clock.postDelayed(watch, 1000)
        val player = ExoPlayer.Builder(this, SoundTapRenderers(this))
            .setMediaSourceFactory(OpeningSources(this))
            .setLoadControl(DefaultLoadControl.Builder().setTargetBufferBytes(roomForBuffer()).build())
            // Второй аргумент: уступать звонкам и навигатору.
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), true,
            )
            .setHandleAudioBecomingNoisy(true)
            // Без этого при погашенном экране телефон усыпляет сеть, и звук обрывается.
            .setWakeMode(C.WAKE_MODE_NETWORK)
            // Иначе ролик в 30 кадров просит экран замедлиться, и вместе с ним замедляется всё приложение.
            .setVideoChangeFrameRateStrategy(C.VIDEO_CHANGE_FRAME_RATE_STRATEGY_OFF)
            .build()
        player.addAnalyticsListener(StreamStats)
        player.addAnalyticsListener(SmoothPicture(player, isTv))
        SoundTap.forget()
        SoundTap.heard = {
            player.currentPosition.also { SoundTap.align(it, SystemClock.elapsedRealtime(), player.playbackParameters.speed) }
        }
        SoundTap.pace = { if (player.isPlaying) player.playbackParameters.speed else 0f }
        fill = StreamFill(this, player).apply { start() }
        Dubber.player = player
        // Нажатие на плеер в шторке возвращает в приложение.
        val screen = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return MediaSession.Builder(this, QueuePlayer(player)).setCallback(Opening).setSessionActivity(screen).build()
    }

    private val isTv get() = packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)

    /** Фильму в высоком качестве обычный запас в 140 МБ занял бы всю память телевизора. Телефону он не мешает. */
    private fun roomForBuffer(): Int =
        if (isTv) (Runtime.getRuntime().maxMemory() / 3).toInt().coerceAtMost(64 shl 20)
        else C.LENGTH_UNSET

    /** Плеер заводит только само приложение. Системе и наушникам после закрытия оживлять его незачем. */
    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? =
        session ?: if (controllerInfo.uid == Process.myUid()) open().also { session = it } else null

    /** Приложение смахнули из списка запущенных: звук замолкает вместе с ним, как на iPhone. */
    override fun onTaskRemoved(rootIntent: Intent?) = close("система: смахнули из списка")

    /** После закрытия система не должна поднимать службу сама. */
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        return START_NOT_STICKY
    }

    /** Раз в секунду смотрит, есть ли ещё приложение: сообщение о закрытии от системы приходит не всегда. */
    private val watch = object : Runnable {
        private var missing = 0

        override fun run() {
            missing = if (Farewell.isGone(this@PlaybackService)) missing + 1 else 0
            if (missing >= 2) close("сторож: приложения больше нет") else clock.postDelayed(this, 1000)
        }
    }

    /**
     * Убирает всё сразу: звук, докачку и карточку плеера в шторке. Штатный `pauseAllPlayersAndStopSelf` только ставит
     * на паузу, а следующее обновление карточки снова поднимает службу, и она висит ещё десять минут.
     */
    private fun close(reason: String) {
        val player = session?.player
        Farewell.note(this, "$reason; плеер ${if (player == null) "уже выключен" else if (player.isPlaying) "играл" else "молчал"}")
        runCatching(::release).onFailure { Farewell.note(this, "плеер не выключился: $it") }
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        getSystemService(NotificationManager::class.java).cancel(DefaultMediaNotificationProvider.DEFAULT_NOTIFICATION_ID)
        stopSelf()
        Farewell.finish(applicationContext)
    }

    override fun onDestroy() {
        if (running === this) running = null
        release()
        super.onDestroy()
    }

    private fun release() {
        clock.removeCallbacks(watch)
        SoundTap.heard = null
        SoundTap.pace = null
        Dubber.player = null
        fill?.stop()
        fill = null
        session?.let {
            // Сначала отвязать: иначе библиотека успела бы ещё раз показать карточку.
            if (isSessionAdded(it)) removeSession(it)
            it.player.release()
            it.release()
        }
        session = null
    }

    companion object {
        private var running: PlaybackService? = null

        /** Приложение закрыто насовсем. Звать из главного потока. */
        fun shutDown() {
            running?.close("экран закрыт насовсем")
        }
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
                OpeningSources.readable(item)
            }
            return Futures.immediateFuture(items.toMutableList())
        }
    }

    /** Обычный вывод звука, только копия отсчётов уходит в [SoundTap]. */
    private class SoundTapRenderers(context: Context) : DefaultRenderersFactory(context) {
        init {
            // Сначала декодер самого устройства, свой берётся только для того, чего оно не умеет.
            setExtensionRendererMode(EXTENSION_RENDERER_MODE_ON)
        }

        override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioTrackPlaybackParams: Boolean): AudioSink =
            DefaultAudioSink.Builder(context).setAudioProcessors(arrayOf(TeeAudioProcessor(SoundTap))).build().let(::ClockedSink)
    }

    /** Рассказывает [SoundTap] время каждого куска звука и то, что слышно сейчас. */
    private class ClockedSink(sink: AudioSink) : ForwardingAudioSink(sink) {
        override fun handleBuffer(buffer: ByteBuffer, presentationTimeUs: Long, encodedAccessUnitCount: Int): Boolean {
            SoundTap.arrives(presentationTimeUs / 1000)
            return super.handleBuffer(buffer, presentationTimeUs, encodedAccessUnitCount)
        }

        override fun getCurrentPositionUs(sourceEnded: Boolean) = super.getCurrentPositionUs(sourceEnded).also {
            if (it != AudioSink.CURRENT_POSITION_NOT_SET) SoundTap.outputs(it / 1000, SystemClock.elapsedRealtime())
        }
    }
}
