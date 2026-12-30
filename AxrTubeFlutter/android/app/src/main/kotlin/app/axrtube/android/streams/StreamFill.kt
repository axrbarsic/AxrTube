package app.axrtube.android.streams

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.StreamKey
import androidx.media3.common.TrackSelectionParameters
import androidx.media3.common.util.UnstableApi
import androidx.media3.common.util.UriUtil
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.hls.HlsManifest
import androidx.media3.exoplayer.hls.offline.HlsDownloader
import androidx.media3.exoplayer.hls.playlist.HlsMultivariantPlaylist
import androidx.media3.exoplayer.offline.Downloader
import androidx.media3.exoplayer.offline.ProgressiveDownloader
import app.axrtube.android.StreamStats
import app.axrtube.android.YouTubeData
import java.util.concurrent.Executors

/** Пока ролик играет, докачивает его целиком: сначала то, что впереди, потом пропущенное перемоткой. */
@OptIn(UnstableApi::class)
class StreamFill(context: Context, private val player: ExoPlayer) : Player.Listener {
    /** Что лежит на телефоне: отрезки подряд «от, до» в секундах. */
    class Kept(val ranges: DoubleArray = DoubleArray(0), val isWhole: Boolean = false)

    /** Ролик и те дорожки, которые сейчас играют. */
    private data class Goal(val item: MediaItem, val tracks: List<StreamKey>)

    private val cache by lazy { StreamCache.of(context) }
    private val clock = Handler(Looper.getMainLooper())
    private val line = Executors.newSingleThreadExecutor()
    private val meter = Executors.newSingleThreadExecutor()
    private val hands = Executors.newFixedThreadPool(CONNECTIONS)
    private var goal: Goal? = null
    private var work: Downloader? = null
    private var isWhole = false
    private var isFirstPass = true
    private var isBlind = false
    private var attempt = 0
    private var restUntil = 0L
    private var measured = -1
    private var turns = 0
    private val tick = object : Runnable {
        override fun run() {
            check()
            clock.postDelayed(this, 1000)
        }
    }

    fun start() {
        player.addListener(this)
        clock.post(tick)
    }

    /** Место, куда перемотали, нужно сейчас: докачка уступает сеть и потом идёт уже оттуда. */
    override fun onPositionDiscontinuity(old: Player.PositionInfo, new: Player.PositionInfo, reason: Int) {
        if (reason != Player.DISCONTINUITY_REASON_SEEK || isWhole) return
        pause()
        isFirstPass = true
    }

    /** Картинку выключили или вернули: плееру нужны сеть и те куски, что держит докачка. */
    override fun onTrackSelectionParametersChanged(parameters: TrackSelectionParameters) {
        val now = C.TRACK_TYPE_VIDEO in parameters.disabledTrackTypes
        if (now == isBlind) return
        isBlind = now
        pause()
        isFirstPass = true
    }

    fun stop() {
        player.removeListener(this)
        clock.removeCallbacks(tick)
        pause()
        reset()
        listOf(line, meter, hands).forEach { it.shutdownNow() }
    }

    private fun reset() {
        goal = null
        isWhole = false
        isFirstPass = true
        attempt = 0
        restUntil = 0
        measured = -1
        kept = Kept()
        isBusy = false
    }

    private fun check() {
        val now = wanted()
        if (now != goal) {
            pause()
            reset()
            goal = now
        }
        if (isCleared) {
            // Кэш очистили: этот ролик заново качать не просили.
            isCleared = false
            pause()
            isWhole = true
            measured = -1
        }
        now ?: return
        val video = StreamKeys.video(now.item.mediaId)
        if (turns++ % 30 == 0) cache.measure()
        if (!isWhole && SystemClock.elapsedRealtime() >= restUntil) {
            when (FillPlan.next(work != null, player.currentPosition, player.bufferedPosition, player.duration)) {
                FillPlan.Step.STOP -> pause()
                FillPlan.Step.START -> if (cache.hasRoom(video)) begin(now)
                FillPlan.Step.WAIT -> if (work != null && !cache.hasRoom(video)) pause()
            }
        }
        isBusy = work != null
        measure(now)
    }

    /** `null`, пока докачивать нечего: эфир, файл с телефона или дорожки ещё не выбраны. */
    private fun wanted(): Goal? {
        val item = player.currentMediaItem ?: return null
        val extras = item.requestMetadata.extras
        if (extras?.getBoolean(YouTubeData.KEEP) != true || extras.getBoolean(YouTubeData.OFFLINE)) return null
        if (player.isCurrentMediaItemLive) return null
        val list = (player.currentManifest as? HlsManifest)?.multivariantPlaylist
        if (item.localConfiguration?.customCacheKey != null) return Goal(item, emptyList())
        // В боевом режиме картинку не качаем и про запас.
        if (C.TRACK_TYPE_VIDEO in player.trackSelectionParameters.disabledTrackTypes) return null
        val picture = list?.variants?.indexOfFirst { it.format.id == StreamStats.pictureId } ?: -1
        if (picture < 0) return null
        val sound = list!!.audios.indexOfFirst { it.url != null && it.format.id == StreamStats.soundId }
        return Goal(
            item,
            listOfNotNull(
                StreamKey(HlsMultivariantPlaylist.GROUP_INDEX_VARIANT, picture),
                if (sound < 0) null else StreamKey(HlsMultivariantPlaylist.GROUP_INDEX_AUDIO, sound),
            ),
        )
    }

    private fun begin(goal: Goal) {
        val fromMs = if (isFirstPass) player.currentPosition else 0
        val work = downloader(goal, fromMs)
        this.work = work
        line.execute {
            val error = runCatching { work.download(null) }.exceptionOrNull()
            clock.post { if (this.work === work) finished(error, fromMs) }
        }
    }

    private fun finished(error: Throwable?, fromMs: Long) {
        work = null
        if (error != null) {
            restUntil = SystemClock.elapsedRealtime() + FillPlan.retryMs(attempt++)
            return
        }
        attempt = 0
        if (fromMs == 0L) isWhole = true
        isFirstPass = false
        measured = -1
    }

    private fun downloader(goal: Goal, fromMs: Long): Downloader {
        if (goal.tracks.isEmpty()) {
            val length = cache.length(goal.item.localConfiguration?.customCacheKey.orEmpty())
            val from = if (length > 0 && player.duration > 0) length * fromMs / player.duration else 0
            return ProgressiveDownloader(goal.item, cache.source(StreamCache.SOUND), hands, from, C.LENGTH_UNSET.toLong())
        }
        return HlsDownloader.Factory(cache.source(StreamCache.SEGMENT)).setExecutor(hands).setStartPositionUs(fromMs * 1000)
            .create(goal.item.buildUpon().setStreamKeys(goal.tracks).build())
    }

    private fun pause() {
        work?.cancel()
        work = null
    }

    /** Полоса скачанного. Считается в стороне: у длинного ролика кусков больше тысячи. */
    private fun measure(goal: Goal) {
        val changes = cache.changes
        if (changes == measured) return
        measured = changes
        val length = player.duration.coerceAtLeast(0) / 1000.0
        val list = (player.currentManifest as? HlsManifest)?.mediaPlaylist
        val key = goal.item.localConfiguration?.customCacheKey
        val isDone = isWhole
        meter.execute {
            val parts = runCatching {
                if (key != null) cache.parts(key).map { it.first * length to it.second * length }
                else list?.segments.orEmpty().filter { part ->
                    StreamKeys.segment(UriUtil.resolve(list!!.baseUri, part.url))?.let(cache::isWhole) == true
                }.map { it.relativeStartTimeUs / 1e6 to (it.relativeStartTimeUs + it.durationUs) / 1e6 }
            }.getOrDefault(emptyList())
            val ranges = FillPlan.joined(parts)
            val covers = ranges.singleOrNull()?.let { it.first < 0.5 && it.second > length - 1 } == true
            if (isDone && covers) runCatching { cache.markWhole(StreamKeys.video(goal.item.mediaId), isSound = goal.tracks.isEmpty()) }
            val found = Kept(ranges.flatMap { listOf(it.first, it.second) }.toDoubleArray(), isDone && covers)
            clock.post { if (this.goal == goal) kept = found }
        }
    }

    companion object {
        /** Несколько соединений переживают плохую сеть лучше одного. */
        private const val CONNECTIONS = 3

        @Volatile var kept = Kept()
            private set

        /** Идёт докачка: счётчик трафика и полоса меняются и на паузе. */
        @Volatile var isBusy = false
            private set

        @Volatile var isCleared = false
    }
}
