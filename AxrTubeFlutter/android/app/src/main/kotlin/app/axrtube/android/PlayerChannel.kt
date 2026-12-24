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
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Команды экрана плееру и обратно: что играет и на каком месте. */
class PlayerChannel(private val context: Context) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, Player.Listener {
    private val clock = Handler(Looper.getMainLooper())
    private var connection: ListenableFuture<MediaController>? = null
    private var player: MediaController? = null
    private var sink: EventChannel.EventSink? = null
    private var tick: Runnable? = null

    fun connect() {
        val token = SessionToken(context, ComponentName(context, PlaybackService::class.java))
        val connection = MediaController.Builder(context, token).buildAsync()
        this.connection = connection
        connection.addListener({
            // Экран мог закрыться раньше, чем ответила служба.
            if (this.connection !== connection || connection.isCancelled) return@addListener
            player = runCatching { connection.get() }.getOrNull()?.also { it.addListener(this) }
            report()
        }, ContextCompat.getMainExecutor(context))
    }

    fun disconnect() {
        stopClock()
        player = null
        connection?.let(MediaController::releaseFuture)
        connection = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val player = player ?: return result.error("not_ready", "Плеер ещё запускается", null)
        when (call.method) {
            "open" -> {
                val address = call.argument<String>("url") ?: return result.error("no_url", "Нет адреса ролика", null)
                player.setMediaItem(item(call, address))
                player.prepare()
                player.play()
            }
            // После конца «играть» начинает сначала.
            "toggle" -> if (player.isPlaying) player.pause() else {
                if (player.playbackState == Player.STATE_ENDED) player.seekTo(0)
                if (player.playbackState == Player.STATE_IDLE) player.prepare()
                player.play()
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
        }
        return MediaItem.Builder()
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

    override fun onEvents(player: Player, events: Player.Events) = report()

    private fun report() {
        val player = player ?: return
        val sink = sink ?: return
        sink.success(
            mapOf(
                "playing" to player.isPlaying,
                "loading" to (player.playbackState == Player.STATE_BUFFERING),
                "position" to player.currentPosition,
                "duration" to player.duration.takeIf { it != C.TIME_UNSET },
                "error" to player.playerError?.let(PlaybackException::getErrorCodeName),
            ),
        )
        stopClock()
        if (player.isPlaying) tick = Runnable(::report).also { clock.postDelayed(it, 500) }
    }

    private fun stopClock() {
        tick?.let(clock::removeCallbacks)
        tick = null
    }
}
