package app.axrtube.android

import androidx.annotation.OptIn
import androidx.media3.common.Format
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime

/** Сведения о потоке для «Статистики для сисадминов». Слушает плеер внутри службы. */
@OptIn(UnstableApi::class)
object StreamStats : AnalyticsListener {
    private var size = VideoSize.UNKNOWN
    private var video: Format? = null
    private var audio: Format? = null
    private var network = 0L
    private var dropped = 0
    private var stalls = 0
    private var hasStarted = false

    /** Имена играющих дорожек в списке качеств. */
    val pictureId get() = video?.id
    val soundId get() = audio?.id

    val height get() = video?.height ?: 0

    fun restart() {
        size = VideoSize.UNKNOWN
        video = null
        audio = null
        dropped = 0
        stalls = 0
        hasStarted = false
    }

    fun map(): Map<String, Any?> {
        val main = video ?: audio
        return mapOf(
            "width" to size.width, "height" to size.height,
            "codec" to (main?.codecs ?: main?.sampleMimeType?.substringAfter('/')),
            "bitrate" to maxOf(main?.bitrate ?: 0, 0), "network" to network, "dropped" to dropped, "stalls" to stalls,
        )
    }

    override fun onVideoSizeChanged(time: EventTime, videoSize: VideoSize) {
        size = videoSize
    }

    override fun onVideoInputFormatChanged(time: EventTime, format: Format, reuse: DecoderReuseEvaluation?) {
        video = format
    }

    override fun onAudioInputFormatChanged(time: EventTime, format: Format, reuse: DecoderReuseEvaluation?) {
        audio = format
    }

    override fun onBandwidthEstimate(time: EventTime, totalLoadTimeMs: Int, totalBytesLoaded: Long, bitrateEstimate: Long) {
        network = bitrateEstimate
    }

    override fun onDroppedVideoFrames(time: EventTime, droppedFrames: Int, elapsedMs: Long) {
        dropped += droppedFrames
    }

    /** Подгрузка в начале и после перемотки остановкой не считается. */
    override fun onPlaybackStateChanged(time: EventTime, state: Int) {
        when (state) {
            Player.STATE_READY -> hasStarted = true
            Player.STATE_BUFFERING -> if (hasStarted) stalls++
        }
    }

    override fun onPositionDiscontinuity(time: EventTime, old: Player.PositionInfo, new: Player.PositionInfo, reason: Int) {
        hasStarted = false
    }
}
