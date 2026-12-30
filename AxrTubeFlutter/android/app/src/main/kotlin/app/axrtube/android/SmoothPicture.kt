package app.axrtube.android

import androidx.annotation.OptIn
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.TrackSelectionParameters
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener

/**
 * Следит, чтобы картинка не дёргалась. Видеочип телевизора теряет кадры на AV1 в 4K, а иногда и падает на нём,
 * поэтому там сразу просим другой вид того же видео, а если кадры всё равно теряются, уменьшаем картинку.
 */
@OptIn(UnstableApi::class)
class SmoothPicture(private val player: ExoPlayer, isTv: Boolean) : AnalyticsListener {
    init {
        // Телевизор рисует приложение в 1080p, даже если сам он 4K: лишнее только дёргается и дольше открывается.
        MediaTracks.ceiling = if (isTv) CALM else Int.MAX_VALUE
        if (isTv) change { avoidAv1(it).setMaxVideoSize(Int.MAX_VALUE, CALM) }
    }

    override fun onDroppedVideoFrames(time: AnalyticsListener.EventTime, droppedFrames: Int, elapsedMs: Long) {
        val height = player.videoFormat?.height ?: return
        if (isTooHard(height, droppedFrames, elapsedMs)) change {
            MediaTracks.ceiling = CALM
            it.setMaxVideoSize(Int.MAX_VALUE, CALM)
        }
    }

    override fun onPlayerError(time: AnalyticsListener.EventTime, error: PlaybackException) {
        val isDecoder = error.errorCode == PlaybackException.ERROR_CODE_DECODING_FAILED ||
            error.errorCode == PlaybackException.ERROR_CODE_DECODER_INIT_FAILED
        if (isDecoder) change { avoidAv1(it) }
    }

    private fun change(how: (TrackSelectionParameters.Builder) -> TrackSelectionParameters.Builder) {
        player.trackSelectionParameters = how(player.trackSelectionParameters.buildUpon()).build()
    }

    /** Нет другого вида — плеер всё равно возьмёт AV1: это просьба, а не запрет. */
    private fun avoidAv1(old: TrackSelectionParameters.Builder) =
        old.setPreferredVideoMimeTypes(MimeTypes.VIDEO_VP9, MimeTypes.VIDEO_H265, MimeTypes.VIDEO_H264)

    companion object {
        private const val CALM = 1080

        /** Теряется больше кадра в секунду, и есть куда уменьшать. Кадры, пропавшие при перемотке, не в счёт. */
        fun isTooHard(height: Int, dropped: Int, elapsedMs: Long) =
            height > CALM && dropped >= 20 && dropped * 1000L > elapsedMs
    }
}
