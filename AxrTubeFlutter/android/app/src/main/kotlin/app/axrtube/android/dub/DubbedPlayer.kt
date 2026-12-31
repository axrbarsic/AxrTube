package app.axrtube.android.dub

import android.os.SystemClock
import androidx.media3.common.Player

/** Ролик, поверх которого говорит голос. */
interface DubbedPlayer {
    /** Место в ролике, миллисекунды. */
    val place: Long
    val pace: Float
    val isSounding: Boolean
    val id: String?
    var softness: Float
}

/** Ролик играет здесь. */
class HerePlayer(private val player: Player) : DubbedPlayer {
    override val place get() = player.currentPosition
    override val pace get() = player.playbackParameters.speed
    override val isSounding get() = player.isPlaying
    override val id get() = player.currentMediaItem?.mediaId
    override var softness: Float
        get() = player.volume
        set(value) {
            player.volume = value
        }
}

/** Ролик играет на телевизоре, а здесь только известно, где он сейчас. Между рассказами время идёт само. */
class AwayPlayer(override val id: String, private val now: () -> Long = SystemClock::elapsedRealtime) : DubbedPlayer {
    private var told = 0L
    private var toldAt = 0L
    private var shown = 0L

    override var isSounding = false
        private set
    override val pace = 1f
    override var softness = 1f

    /** Рассказ идёт к нам по-разному долго. Чуть отставший — ещё не перемотка: часы просто ждут его. */
    override val place: Long
        get() {
            val real = told + if (isSounding) now() - toldAt else 0
            if (real > shown || shown - real > SLACK) shown = real
            return shown
        }

    fun tell(position: Long, isPlaying: Boolean) {
        told = position
        toldAt = now()
        isSounding = isPlaying
    }

    private companion object {
        const val SLACK = 2_000L
    }
}
