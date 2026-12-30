package app.axrtube.android

import android.content.ComponentName
import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import app.axrtube.android.film.FilmTracks
import app.axrtube.android.film.SiteFilm
import app.axrtube.android.streams.StreamFill
import io.flutter.embedding.engine.renderer.FlutterRenderer
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs

/** Команды экрана плееру и обратно: что играет и на каком месте. */
class PlayerChannel(private val context: Context, renderer: FlutterRenderer) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, Player.Listener {
    private val clock = Handler(Looper.getMainLooper())
    private var connection: ListenableFuture<MediaController>? = null
    private var player: MediaController? = null
    private var sink: EventChannel.EventSink? = null
    private var tick: Runnable? = null
    private val picture = VideoTexture(renderer, ::report)

    fun connect() {
        picture.start()
        val token = SessionToken(context, ComponentName(context, PlaybackService::class.java))
        val connection = MediaController.Builder(context, token).buildAsync()
        this.connection = connection
        connection.addListener({
            // Экран мог закрыться раньше, чем ответила служба.
            if (this.connection !== connection || connection.isCancelled) return@addListener
            player = runCatching { connection.get() }.getOrNull()?.also {
                it.addListener(this)
                picture.attach(it)
            }
            report()
        }, ContextCompat.getMainExecutor(context))
    }

    fun pause() {
        player?.pause()
    }

    fun disconnect() {
        stopClock()
        picture.release()
        player = null
        connection?.let(MediaController::releaseFuture)
        connection = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val player = player ?: return result.error("not_ready", "Плеер ещё запускается", null)
        when (call.method) {
            "open" -> {
                val address = call.argument<String>("url") ?: return result.error("no_url", "Нет адреса ролика", null)
                if (call.argument<String>("id") != player.currentMediaItem?.mediaId) {
                    Traffic.restart()
                    StreamStats.restart()
                }
                val start = (call.argument<Number>("start") ?: 0).toLong()
                // Чужой эфир начинается с того, что идёт сейчас, а не с самого старого куска.
                val isAir = call.argument<Any>("headers") != null && call.argument<Boolean>("live") == true
                val item = item(call, address)
                MediaTracks.see(player, call.argument<Boolean>("blind") != true)
                // Боевой режим включили посреди того же фильма: меняется только картинка, звук не прерывается.
                val isSame = call.argument<Boolean>("same") == true
                if (MediaTracks.isSame(player, item, isSame)) {
                    // С телефона мог прийти тот же ролик, но с другого места.
                    if (isSame && call.argument<Boolean>("live") != true && abs(player.currentPosition - start) > 5000) player.seekTo(start)
                    player.play()
                    return result.success(null)
                }
                player.setMediaItem(item, if (isAir) C.TIME_UNSET else start)
                player.prepare()
                player.play()
            }
            // После конца «играть» начинает сначала.
            "toggle" -> if (player.isPlaying) player.pause() else {
                if (player.playbackState == Player.STATE_ENDED) player.seekTo(0)
                if (player.playbackState == Player.STATE_IDLE) player.prepare()
                player.play()
            }
            "speed" -> player.setPlaybackSpeed((call.arguments as Number).toFloat())
            "quality" -> MediaTracks.limit(player, (call.arguments as Number?)?.toInt())
            "sound" -> if (!FilmTracks.choose(player, call.arguments as String?)) MediaTracks.prefer(player, call.arguments as String?)
            "stop" -> {
                player.stop()
                player.clearMediaItems()
            }
            "seek" -> player.seekTo((call.arguments as Number).toLong())
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun item(call: MethodCall, address: String): MediaItem {
        val extras = Bundle().apply {
            putString(YouTubeData.AGENT, call.argument("agent"))
            putString(YouTubeData.MIME, call.argument("mime"))
            putString(YouTubeData.SOUND, call.argument("sound"))
            putBoolean(YouTubeData.KEEP, call.argument("keep") ?: false)
            call.argument<Map<String, String>>("headers")?.let { putBundle(SiteFilm.HEADERS, SiteFilm.pack(it)) }
            putBoolean(YouTubeData.OFFLINE, call.argument("offline") ?: false)
        }
        return MediaItem.Builder()
            .setMediaId(call.argument<String>("id").orEmpty())
            .setRequestMetadata(
                MediaItem.RequestMetadata.Builder().setMediaUri(android.net.Uri.parse(address)).setExtras(extras).build(),
            )
            .setMediaMetadata(
                MediaMetadata.Builder().setTitle(call.argument("title")).setArtist(call.argument("artist"))
                    .setArtworkUri(call.argument<String>("artwork")?.let(android.net.Uri::parse)).build(),
            )
            .build()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        report()
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        stopClock()
    }

    /** Дошёл ли до экрана хоть один кадр этого ролика. */
    private var isShown = false

    override fun onRenderedFirstFrame() {
        isShown = true
    }

    override fun onMediaItemTransition(item: MediaItem?, reason: Int) {
        isShown = false
    }

    override fun onVideoSizeChanged(size: VideoSize) = picture.resize(size.width, size.height)

    override fun onEvents(player: Player, events: Player.Events) = report()

    private fun report() {
        val player = player ?: return
        val sink = sink ?: return
        sink.success(
            mapOf(
                "playing" to player.isPlaying,
                "wants" to player.playWhenReady,
                "loading" to (player.playbackState == Player.STATE_BUFFERING),
                "ended" to (player.playbackState == Player.STATE_ENDED),
                "video" to player.currentMediaItem?.mediaId,
                "texture" to picture.id,
                "shown" to isShown,
                "width" to player.videoSize.width,
                "height" to player.videoSize.height,
                "buffered" to player.bufferedPosition,
                "position" to player.currentPosition,
                "duration" to player.duration.takeIf { it != C.TIME_UNSET },
                "kept" to StreamFill.kept.ranges,
                "whole" to StreamFill.kept.isWhole,
                "traffic" to Traffic.bytes,
                "stats" to StreamStats.map(),
                "pictures" to MediaTracks.pictures(player.currentTracks),
                "sounds" to if (FilmTracks.isFilm(player)) FilmTracks.sounds(player.currentTracks) else MediaTracks.sounds(player.currentTracks),
                "error" to player.playerError?.let(PlaybackException::getErrorCodeName),
            ),
        )
        stopClock()
        // Пока ролик качается, счётчик трафика идёт и на паузе.
        if (player.isPlaying || player.isLoading || StreamFill.isBusy) tick = Runnable(::report).also { clock.postDelayed(it, 250) }
    }

    private fun stopClock() {
        tick?.let(clock::removeCallbacks)
        tick = null
    }
}
